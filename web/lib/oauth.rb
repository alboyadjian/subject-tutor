# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require_relative 'config'

class Oauth
  class Error < StandardError; end

  attr_accessor :http_requester

  def initialize(http_requester: nil)
    self.http_requester = http_requester
  end

  def authorize_url(state:)
    query = URI.encode_www_form(
      access_type: 'online',
      client_id: Config.oauth_client_id,
      prompt: 'select_account',
      redirect_uri: Config.oauth_callback_url,
      response_type: 'code',
      scope: Config.oauth_scopes,
      state:
    )
    "#{Config.oauth_authorize_url}?#{query}"
  end

  def authenticate!(code:)
    tokens = exchange_code(code)
    profile = fetch_userinfo(tokens.fetch('access_token'))
    build_identity(profile)
  rescue KeyError, JSON::ParserError => e
    raise Error, "Invalid OAuth response: #{e.message}"
  end

  private def exchange_code(code)
    uri = URI.parse(Config.oauth_token_url)
    request = Net::HTTP::Post.new(uri)
    request['Accept'] = 'application/json'
    request['Content-Type'] = 'application/x-www-form-urlencoded'
    request.body = token_request_body(code)
    perform_json_request(uri, request, 'Token exchange')
  end

  private def token_request_body(code)
    URI.encode_www_form(
      client_id: Config.oauth_client_id,
      client_secret: Config.oauth_client_secret,
      code: code.to_s,
      grant_type: 'authorization_code',
      redirect_uri: Config.oauth_callback_url
    )
  end

  private def fetch_userinfo(access_token)
    uri = URI.parse(Config.oauth_userinfo_url)
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/json'
    request['Authorization'] = "Bearer #{access_token}"
    perform_json_request(uri, request, 'Userinfo request')
  end

  private def perform_json_request(uri, request, label)
    response = execute_http(uri, request)
    unless response.is_a?(Net::HTTPSuccess)
      raise Error, "#{label} failed (#{response.code}): #{response.body}"
    end

    JSON.parse(response.body)
  end

  private def execute_http(uri, request)
    return http_requester.call(uri, request) if http_requester

    Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == 'https') do |http|
      http.request(request)
    end
  end

  private def build_identity(profile)
    sub = profile.fetch('sub').to_s.strip
    email = profile.fetch('email').to_s.strip
    raise Error, 'OAuth userinfo missing sub or email' if sub.empty? || email.empty?

    {
      account_id: "google_#{sub}", display_name: profile['name'] || email,
      email:, email_verified: profile['email_verified'] == true,
      family_name: profile['family_name'], given_name: profile['given_name'],
      hosted_domain: profile['hd']
    }
  end
end
