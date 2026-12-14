# frozen_string_literal: true

require 'base64'
require 'rack'
require 'stringio'

module HttpApiEvent
  class << self
    def to_rack_env(event)
      headers = normalize_headers(event['headers'] || {})
      raw_body = decode_request_body(event)
      env = base_rack_env(event, headers, raw_body)
      apply_headers(env, headers, raw_body)

      cookie = build_cookie_header(event, headers)
      env['HTTP_COOKIE'] = cookie if cookie
      env
    end

    def normalize_headers(headers)
      headers.transform_keys(&:downcase).transform_values do |header_value|
        header_value.is_a?(Array) ? header_value.join(', ') : header_value.to_s
      end
    end

    private def base_rack_env(event, headers, raw_body)
      http = (event['requestContext'] || {})['http'] || {}
      server_name, server_port, scheme = server_address(event, headers)

      rack_core_env(event, http, raw_body).merge(
        Rack::RACK_URL_SCHEME => scheme,
        Rack::SERVER_NAME => server_name,
        Rack::SERVER_PORT => server_port
      )
    end

    private def rack_core_env(event, http, raw_body)
      env = {
        Rack::PATH_INFO => event['rawPath'].to_s.empty? ? '/' : event['rawPath'],
        Rack::QUERY_STRING => event['rawQueryString'].to_s,
        Rack::RACK_ERRORS => $stderr, Rack::RACK_INPUT => StringIO.new(raw_body),
        Rack::SCRIPT_NAME => '',
        Rack::REQUEST_METHOD => (http['method'] || event['httpMethod'] || 'GET').upcase
      }
      source_ip = http['sourceIp'].to_s.strip
      env['REMOTE_ADDR'] = source_ip unless source_ip.empty?
      env
    end

    private def server_address(event, headers)
      server_name, server_port = headers['host'].to_s.split(':', 2)
      domain_name = (event['requestContext'] || {})['domainName'].to_s
      server_name = domain_name if server_name.to_s.empty?
      scheme = headers['x-forwarded-proto'] || 'https'
      port = server_port || (scheme == 'https' ? '443' : '80')

      [server_name.empty? ? 'localhost' : server_name, port, scheme]
    end

    private def decode_request_body(event)
      raw_body = event['body'].to_s
      return Base64.decode64(raw_body) if event['isBase64Encoded'] && !raw_body.empty?

      raw_body
    end

    private def apply_headers(env, headers, raw_body)
      headers.each do |header_name, header_value|
        next if header_name == 'cookie'

        env[rack_header_key(header_name)] = header_value
      end

      env['CONTENT_LENGTH'] ||= raw_body.bytesize.to_s unless raw_body.empty?
    end

    private def rack_header_key(header_name)
      return 'CONTENT_TYPE' if header_name == 'content-type'
      return 'CONTENT_LENGTH' if header_name == 'content-length'

      "HTTP_#{header_name.upcase.tr('-', '_')}"
    end

    private def build_cookie_header(event, headers)
      parts = Array(event['cookies']).map(&:to_s)
      parts.concat(headers['cookie'].to_s.split(';')) unless headers['cookie'].to_s.empty?
      joined = parts.map(&:strip).reject(&:empty?).uniq.join('; ')
      joined.empty? ? nil : joined
    end
  end
end
