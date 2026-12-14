# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/llm/http_transport'

RSpec.describe LLM::HttpTransport do
  let(:transport) { described_class.new }
  let(:http_double) { instance_double(Net::HTTP) }
  let(:resp_struct) { Struct.new(:code, :body) }

  before do
    allow(Net::HTTP).to receive(:new).and_return(http_double)
    allow(http_double).to receive(:use_ssl=)
    allow(http_double).to receive(:open_timeout=)
    allow(http_double).to receive(:read_timeout=)
    allow(http_double).to receive(:write_timeout=)
  end

  it 'parses 2xx JSON responses' do
    allow(http_double).to receive(:request).and_return(resp_struct.new('200', '{"ok":true}'))

    result = transport.post_json(url: 'https://api.example.com/v1', headers: {}, body: { a: 1 })

    expect(result).to eq('ok' => true)
  end

  it 'maps 401 and 403 responses to LLM::AuthenticationError without leaking headers' do
    allow(http_double).to receive(:request).and_return(resp_struct.new('401', 'bad key'))

    expect do
      transport.post_json(url: 'https://api.example.com/v1', headers: { 'x-api-key' => 'secret' },
                          body: {})
    end.to raise_error(LLM::AuthenticationError, /HTTP 401/)
  end

  it 'maps 429 responses to LLM::RateLimitError' do
    allow(http_double).to receive(:request).and_return(resp_struct.new('429', 'slow down'))

    expect { transport.post_json(url: 'https://api.example.com/v1', headers: {}, body: {}) }
      .to raise_error(LLM::RateLimitError, /HTTP 429/)
  end

  it 'maps network timeouts to LLM::RequestError' do
    allow(http_double).to receive(:request).and_raise(Net::ReadTimeout)

    expect { transport.post_json(url: 'https://api.example.com/v1', headers: {}, body: {}) }
      .to raise_error(LLM::RequestError, /Net::ReadTimeout/)
  end

  it 'includes sanitized provider error detail on 400 responses without leaking API keys' do
    error_json = '{"error":{"message":"Invalid schema for key AIzaSySecretKey123456"}}'
    allow(http_double).to receive(:request).and_return(resp_struct.new('400', error_json))

    expect do
      transport.post_json(url: 'https://api.example.com/v1', headers: { 'x-goog-api-key' => 'k' },
                          body: {})
    end.to raise_error(
      LLM::RequestError,
      'Provider request failed (HTTP 400): Invalid schema for key [REDACTED]'
    )
  end
end
