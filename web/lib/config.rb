# frozen_string_literal: true

require 'uri'

module Config
  LOCAL_FALLBACK_EMAIL_HMAC_SECRET = (
    'local-dev-only-email-hmac-secret-not-for-production-' * 2
  ).freeze

  LOCAL_FALLBACK_SESSION_SECRET = (
    'local-dev-only-session-secret-not-for-production-' * 2
  ).freeze

  SSM_PARAM_MAP = {
    'EMAIL_HMAC_SECRET_PARAM' => 'EMAIL_HMAC_SECRET',
    'GEMINI_API_KEY_PARAM' => 'GEMINI_API_KEY',
    'OAUTH_CLIENT_ID_PARAM' => 'OAUTH_CLIENT_ID',
    'OAUTH_CLIENT_SECRET_PARAM' => 'OAUTH_CLIENT_SECRET',
    'SESSION_SECRET_PARAM' => 'SESSION_SECRET'
  }.freeze

  class << self
    def rack_env = ENV.fetch('RACK_ENV', 'development')
    def production? = rack_env == 'production'
    def test? = rack_env == 'test'
    def aws_region = read_env('AWS_REGION') || read_env('AWS_DEFAULT_REGION') || 'us-east-1'
    def aws_endpoint_url = read_env('AWS_ENDPOINT_URL')
    def dynamodb_endpoint = read_env('DYNAMODB_ENDPOINT') || aws_endpoint_url
    def s3_endpoint = read_env('S3_ENDPOINT') || aws_endpoint_url
    def kms_endpoint = read_env('KMS_ENDPOINT') || aws_endpoint_url
    def app_version = read_env('APP_VERSION') || 'dev'
    def app_table = read_env('APP_TABLE') || 'subject-tutor-dev'
    def materials_bucket = read_env('MATERIALS_BUCKET') || 'subject-tutor-dev-materials'
    def byok_kms_key_id = read_env('BYOK_KMS_KEY_ID') || 'alias/subject-tutor-dev-byok'
    def public_url = (read_env('PUBLIC_URL') || 'http://127.0.0.1:9292').chomp('/')
    def jobs_runner = read_env('JOBS_RUNNER') || (local_mode? ? 'inline' : 'lambda_self')
    def oauth_client_id = read_env('OAUTH_CLIENT_ID')
    def oauth_client_secret = read_env('OAUTH_CLIENT_SECRET')
    def oauth_authorize_url = read_env('OAUTH_AUTHORIZE_URL') || 'https://accounts.google.com/o/oauth2/v2/auth'
    def oauth_token_url = read_env('OAUTH_TOKEN_URL') || 'https://oauth2.googleapis.com/token'
    def oauth_userinfo_url = read_env('OAUTH_USERINFO_URL') || 'https://openidconnect.googleapis.com/v1/userinfo'
    def oauth_scopes = read_env('OAUTH_SCOPES') || 'openid email profile'
    def gemini_api_key = read_env('GEMINI_API_KEY')
    def ssm_param_map = SSM_PARAM_MAP
    def oauth_callback_url = "#{public_url}/api/oauth/callback"

    def oauth_configured?
      configured_secret?(oauth_client_id) && configured_secret?(oauth_client_secret)
    end

    def email_hmac_secret
      read_secret('EMAIL_HMAC_SECRET', LOCAL_FALLBACK_EMAIL_HMAC_SECRET)
    end

    def local_endpoint?(endpoint_url)
      return false if endpoint_url.nil? || endpoint_url.to_s.strip.empty?

      uri = URI.parse(endpoint_url.to_s.strip)
      %w[http https].include?(uri.scheme) && %w[127.0.0.1 localhost].include?(uri.host)
    rescue URI::InvalidURIError
      false
    end

    def local_mode?
      return false unless rack_env == 'development' && read_env('AWS_LAMBDA_FUNCTION_NAME').nil?

      endpoints = [aws_endpoint_url, dynamodb_endpoint, s3_endpoint, kms_endpoint].compact
      !endpoints.empty? && endpoints.all? { |endpoint| local_endpoint?(endpoint) }
    end

    def session_secret
      read_secret('SESSION_SECRET', LOCAL_FALLBACK_SESSION_SECRET)
    end

    private def read_secret(env_key, local_fallback)
      secret = read_env(env_key)
      return secret if configured_secret?(secret)
      return local_fallback if local_mode? || test?

      raise "#{env_key} is missing or set to REPLACE_ME outside local/test mode"
    end

    private def configured_secret?(candidate)
      !candidate.nil? && candidate != 'REPLACE_ME'
    end

    def aws_client_options(endpoint: nil, force_path_style: false)
      client_arguments = { region: aws_region }
      trimmed = endpoint.to_s.strip
      client_arguments.merge!(local_endpoint_options(trimmed)) unless trimmed.empty?
      client_arguments[:force_path_style] = true if force_path_style
      client_arguments
    end

    private def local_endpoint_options(trimmed_endpoint)
      return { endpoint: trimmed_endpoint } unless local_endpoint?(trimmed_endpoint)

      {
        access_key_id: ENV.fetch('AWS_ACCESS_KEY_ID', 'test'),
        endpoint: trimmed_endpoint,
        secret_access_key: ENV.fetch('AWS_SECRET_ACCESS_KEY', 'test')
      }
    end

    private def read_env(env_key)
      raw_value = ENV.fetch(env_key, nil).to_s.strip
      raw_value.empty? ? nil : raw_value
    end
  end
end
