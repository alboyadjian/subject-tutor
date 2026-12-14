# frozen_string_literal: true

ENV['BUNDLE_WITHOUT'] ||= 'development:test'

require 'base64'
require 'bundler/setup'

require_relative 'lib/config'
require_relative 'lib/http_api_event'
require_relative 'lib/jobs/runner'
require_relative 'services/secrets'

# Secrets must load into ENV before `app.rb` initializes `Config.session_secret`.
Secrets.load! unless Config.local_mode?

require_relative 'app'

module SubjectTutor
  # AWS Lambda entrypoint configured by `web/bin/deploy` as
  # `lambda_handler.SubjectTutor::AwsHandler.process`.
  #
  # Lives under `SubjectTutor::` because `aws_lambda_ric` defines a top-level
  # `LambdaHandler` class.
  module AwsHandler
    TEXT_PREFIXES = %w[text/ application/json application/javascript application/xml].freeze
    BINARY_PREFIXES = %w[image/ application/octet-stream application/pdf font/].freeze

    class << self
      # Dispatches an incoming Lambda event to either the async job runner or
      # the Sinatra Rack app:
      # - events with `job_type` run `Jobs::Runner.execute_event`
      # - HTTP API v2 events convert via `HttpApiEvent.to_rack_env`
      def process(event:, **_lambda_metadata)
        normalized_event = stringify_keys(event)
        return process_job_event(normalized_event) if normalized_event['job_type']

        status, headers, body = App.call(HttpApiEvent.to_rack_env(normalized_event))
        build_response(status, headers, collect_body(body))
      end

      # `Ingestion::Pipeline#run!` already logs and persists `ingest_failed`, so
      # catching `StandardError` here stops AWS Lambda from retrying async jobs.
      private def process_job_event(event)
        Jobs::Runner.execute_event(event)
        { 'job_type' => event['job_type'], 'ok' => true }
      rescue ArgumentError
        raise
      rescue StandardError => e
        { 'error' => e.class.name, 'job_type' => event['job_type'], 'ok' => false }
      end

      private def collect_body(body)
        response_body = +''
        body.each { |part| response_body << part }
        body.close if body.respond_to?(:close)
        response_body
      end

      private def build_response(status, headers, response_body)
        rack_headers = headers.transform_keys(&:to_s)
        raw_cookies = rack_headers.delete('set-cookie') || rack_headers.delete('Set-Cookie')
        binary = binary_content?(rack_headers['content-type'] || rack_headers['Content-Type'])

        {
          'body' => binary ? Base64.strict_encode64(response_body) : response_body,
          'cookies' => extract_set_cookies(raw_cookies),
          'headers' => HttpApiEvent.normalize_headers(rack_headers),
          'isBase64Encoded' => binary,
          'statusCode' => status
        }
      end

      private def extract_set_cookies(raw_cookies)
        return [] if raw_cookies.nil?

        Array(raw_cookies)
          .flat_map { |entry| entry.to_s.split(/\n+/) }
          .map(&:strip)
          .reject(&:empty?)
      end

      private def binary_content?(content_type)
        normalized = content_type.to_s.downcase
        return false if normalized.empty? || normalized.start_with?(*TEXT_PREFIXES)
        return false if normalized.include?('+json') || normalized.include?('+xml')

        normalized.start_with?(*BINARY_PREFIXES)
      end

      private def stringify_keys(node)
        case node
        when Hash then node.each_with_object({}) { |(k, v), memo| memo[k.to_s] = stringify_keys(v) }
        when Array then node.map { |entry| stringify_keys(entry) }
        else node
        end
      end
    end
  end
end
