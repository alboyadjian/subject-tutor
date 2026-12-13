# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Config do
  around do |example|
    saved_env = ENV.to_h
    example.run
  ensure
    ENV.replace(saved_env)
  end

  describe '.local_mode?' do
    it 'returns true in development with localhost/127.0.0.1 endpoints and no Lambda env' do
      ENV['RACK_ENV'] = 'development'
      ENV.delete('AWS_LAMBDA_FUNCTION_NAME')
      ENV['AWS_ENDPOINT_URL'] = 'http://127.0.0.1:4566'
      ENV.delete('DYNAMODB_ENDPOINT')
      ENV.delete('S3_ENDPOINT')
      ENV.delete('KMS_ENDPOINT')

      expect(described_class.local_mode?).to be(true)
    end

    it 'returns false when AWS_LAMBDA_FUNCTION_NAME is set' do
      ENV['RACK_ENV'] = 'development'
      ENV['AWS_LAMBDA_FUNCTION_NAME'] = 'subject-tutor-dev'
      ENV['AWS_ENDPOINT_URL'] = 'http://127.0.0.1:4566'

      expect(described_class.local_mode?).to be(false)
    end

    it 'returns false when RACK_ENV is production' do
      ENV['RACK_ENV'] = 'production'
      ENV.delete('AWS_LAMBDA_FUNCTION_NAME')
      ENV['AWS_ENDPOINT_URL'] = 'http://127.0.0.1:4566'

      expect(described_class.local_mode?).to be(false)
    end

    it 'returns false when no local AWS endpoint is configured' do
      ENV['RACK_ENV'] = 'development'
      ENV.delete('AWS_LAMBDA_FUNCTION_NAME')
      ENV.delete('AWS_ENDPOINT_URL')
      ENV.delete('DYNAMODB_ENDPOINT')
      ENV.delete('S3_ENDPOINT')
      ENV.delete('KMS_ENDPOINT')

      expect(described_class.local_mode?).to be(false)
    end

    it 'returns false when any endpoint points to a non-local host' do
      ENV['RACK_ENV'] = 'development'
      ENV.delete('AWS_LAMBDA_FUNCTION_NAME')
      ENV['AWS_ENDPOINT_URL'] = 'https://dynamodb.us-east-1.amazonaws.com'

      expect(described_class.local_mode?).to be(false)
    end
  end
end
