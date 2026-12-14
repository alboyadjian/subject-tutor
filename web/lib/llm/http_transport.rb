# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require_relative 'errors'

module LLM
  class HttpTransport
    DEFAULT_TIMEOUT = 24
    HANDSHAKE_TIMEOUT = 5
    NETWORK_ERRORS = [
      Errno::ECONNREFUSED, Errno::ECONNRESET, Net::OpenTimeout,
      Net::ReadTimeout, OpenSSL::SSL::SSLError, SocketError, Timeout::Error
    ].freeze

    def post_json(url:, headers:, body:, timeout: DEFAULT_TIMEOUT)
      uri = URI.parse(url)
      response = perform_request(uri, headers, JSON.generate(body), timeout)
      handle_response(response)
    rescue *NETWORK_ERRORS => e
      raise RequestError, "LLM network error: #{e.class}"
    end

    private def perform_request(uri, headers, json_body, timeout)
      http = build_http(uri, timeout)
      all_headers = headers.merge('Content-Type' => 'application/json')
      request = Net::HTTP::Post.new(uri.request_uri, all_headers)
      request.body = json_body
      http.request(request)
    end

    private def build_http(uri, timeout)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == 'https'
      http.open_timeout = [timeout, HANDSHAKE_TIMEOUT].min
      http.read_timeout = timeout
      http.write_timeout = [timeout, HANDSHAKE_TIMEOUT].min if http.respond_to?(:write_timeout=)
      http
    end

    private def handle_response(response)
      code = response.code.to_i
      return parse_body(response.body) if code.between?(200, 299)

      if [401, 403].include?(code)
        raise AuthenticationError, "Provider rejected credentials (HTTP #{code})"
      end
      raise RateLimitError, 'Provider rate limit reached (HTTP 429)' if code == 429

      raise RequestError, "Provider request failed (HTTP #{code})"
    end

    private def parse_body(raw_body)
      JSON.parse(raw_body.to_s)
    rescue JSON::ParserError
      raise InvalidResponseError, 'Provider returned non-JSON response'
    end
  end
end
