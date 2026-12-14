# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require_relative '../app_logger'
require_relative 'errors'

module LLM
  # Sends JSON POST requests to LLM endpoints and maps HTTP/network failures to
  # `LLM::Error` subclasses while logging sanitized error details.
  class HttpTransport
    DEFAULT_TIMEOUT = 120
    HANDSHAKE_TIMEOUT = 5
    NETWORK_ERRORS = [
      Errno::ECONNREFUSED, Errno::ECONNRESET, Net::OpenTimeout,
      Net::ReadTimeout, OpenSSL::SSL::SSLError, SocketError, Timeout::Error
    ].freeze

    # Posts `body` as JSON to `url` and returns the parsed JSON response hash.
    #
    # Raises:
    # - `AuthenticationError` on HTTP 401 or 403
    # - `RateLimitError` on HTTP 429
    # - `RequestError` on other non-2xx statuses (including sanitized provider
    #   error message) or network errors
    # - `InvalidResponseError` when a 2xx body is not valid JSON
    def post_json(url:, headers:, body:, timeout: DEFAULT_TIMEOUT)
      uri = URI.parse(url)
      response = perform_request(uri, headers, JSON.generate(body), timeout)
      handle_response(response, uri)
    rescue *NETWORK_ERRORS => e
      AppLogger.error('llm_network_error', error_class: e.class.name, host: uri&.host.to_s)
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

    private def handle_response(response, uri)
      code = response.code.to_i
      return parse_body(response.body) if code.between?(200, 299)

      detail = extract_error_detail(response.body)
      log_http_error(uri, code, detail)
      raise_http_error(code, detail)
    end

    private def raise_http_error(code, detail)
      if [401, 403].include?(code)
        raise AuthenticationError, "Provider rejected credentials (HTTP #{code})"
      end
      raise RateLimitError, 'Provider rate limit reached (HTTP 429)' if code == 429

      suffix = detail.empty? ? '' : ": #{detail}"
      raise RequestError, "Provider request failed (HTTP #{code})#{suffix}"
    end

    private def log_http_error(uri, code, detail)
      AppLogger.error(
        'llm_http_error', detail:, host: uri.host.to_s, path: uri.path.to_s, status: code
      )
    end

    private def extract_error_detail(raw_body)
      parsed = JSON.parse(raw_body.to_s)
      msg = parsed.dig('error', 'message') || parsed['message'] || ''
      AppLogger.redact(msg.to_s.gsub(/\s+/, ' ').strip)[0, 300]
    rescue JSON::ParserError
      ''
    end

    private def parse_body(raw_body)
      JSON.parse(raw_body.to_s)
    rescue JSON::ParserError
      raise InvalidResponseError, 'Provider returned non-JSON response'
    end
  end
end
