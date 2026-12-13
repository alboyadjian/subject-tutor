# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Secrets do
  let(:ssm_response_class) { Struct.new(:parameter) }
  let(:ssm_parameter_class) { Struct.new(:value) }
  let(:client_id_param) { '/st/dev/oauth-client-id' }
  let(:hmac_param) { '/st/dev/email-hmac-secret' }

  around do |example|
    saved_env = ENV.to_h
    described_class.reset!
    example.run
  ensure
    ENV.replace(saved_env)
    described_class.reset!
  end

  describe '.load!' do
    let(:fake_ssm) do
      client = instance_spy(Aws::SSM::Client)
      allow(client).to receive(:get_parameter) do |args|
        responses = {
          client_id_param => 'real-client-id',
          hmac_param => 'real-hmac-pepper'
        }
        ssm_response_class.new(ssm_parameter_class.new(responses.fetch(args[:name])))
      end
      client
    end

    it 'loads empty or placeholder SSM parameters into ENV and keeps existing values' do
      ENV['RACK_ENV'] = 'production'
      ENV['OAUTH_CLIENT_ID_PARAM'] = client_id_param
      ENV['OAUTH_CLIENT_ID'] = 'REPLACE_ME'
      ENV['GEMINI_API_KEY_PARAM'] = '/st/dev/gemini-api-key'
      ENV['GEMINI_API_KEY'] = 'already-set-key'
      ENV['EMAIL_HMAC_SECRET_PARAM'] = hmac_param
      ENV.delete('EMAIL_HMAC_SECRET')

      described_class.load!(client: fake_ssm)

      loaded_values = [
        ENV.fetch('OAUTH_CLIENT_ID', nil),
        ENV.fetch('GEMINI_API_KEY', nil),
        ENV.fetch('EMAIL_HMAC_SECRET', nil)
      ]
      expect(loaded_values).to eq(%w[real-client-id already-set-key real-hmac-pepper])
    end

    it 'skips SSM calls in local_mode?' do
      ENV['RACK_ENV'] = 'development'
      ENV.delete('AWS_LAMBDA_FUNCTION_NAME')
      ENV['AWS_ENDPOINT_URL'] = 'http://127.0.0.1:4566'

      described_class.load!(client: fake_ssm)

      expect(fake_ssm).not_to have_received(:get_parameter)
    end
  end
end
