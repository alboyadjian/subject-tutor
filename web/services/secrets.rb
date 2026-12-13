# frozen_string_literal: true

require 'aws-sdk-ssm'
require_relative '../lib/config'

module Secrets
  @loaded = false

  class << self
    def loaded?
      @loaded
    end

    def reset!
      @loaded = false
    end

    def load!(client: nil, force: false)
      return if (Config.local_mode? || @loaded) && !force

      ssm_client = client
      Config.ssm_param_map.each do |param_env, secret_env|
        ssm_client = load_parameter(param_env, secret_env, ssm_client)
      end

      @loaded = true
    end

    private def load_parameter(param_env, secret_env, ssm_client)
      current = ENV.fetch(secret_env, nil).to_s.strip
      param_name = ENV.fetch(param_env, nil).to_s.strip
      return ssm_client if (!current.empty? && current != 'REPLACE_ME') || param_name.empty?

      ssm_client ||= Aws::SSM::Client.new(region: Config.aws_region)
      response = ssm_client.get_parameter(name: param_name, with_decryption: true)
      ENV[secret_env] = response.parameter.value
      ssm_client
    end
  end
end
