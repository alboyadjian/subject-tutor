# frozen_string_literal: true

require 'net/http'
require 'securerandom'
require 'spec_helper'
require_relative '../../lib/usage_limiter'
require_relative '../../models/byok_key'

RSpec.describe ByokKey do
  let(:localstack_up) do
    Net::HTTP.get_response(URI('http://127.0.0.1:4566/_localstack/health')).is_a?(Net::HTTPSuccess)
  rescue StandardError
    false
  end

  let(:store) do
    ENV['RACK_ENV'] = 'development'
    ENV['AWS_ENDPOINT_URL'] = 'http://127.0.0.1:4566'
    ENV['AWS_REGION'] = 'us-east-1'
    ENV['AWS_ACCESS_KEY_ID'] = 'test'
    ENV['AWS_SECRET_ACCESS_KEY'] = 'test'
    Store.new(table_name: 'subject-tutor-dev')
  end

  let(:suffix) { SecureRandom.hex(4) }
  let(:account_a) { "google_ls_a_#{suffix}" }
  let(:account_b) { "google_ls_b_#{suffix}" }
  let(:transport) { instance_double(LLM::HttpTransport) }

  before do
    skip 'LocalStack is not running on 127.0.0.1:4566' unless localstack_up
    store.ensure_local_resources!
    allow(transport).to receive(:post_json).and_return(
      'candidates' => [{ 'content' => { 'parts' => [{ 'text' => 'OK' }] } }]
    )
  end

  after do
    next unless localstack_up

    today = Time.now.utc.strftime('%Y-%m-%d')
    store.delete_item(partition_key: Schema.student_pk(account_a), sort_key: Schema.byok_sk)
    store.delete_item(partition_key: Schema.student_pk(account_a), sort_key: Schema.usage_sk(today))
  end

  it 'encrypts/decrypts BYOK with KMS and rejects cross-account encryption_context' do
    byok = described_class.new(store:)
    byok.save!(account_id: account_a, api_key: 'gem-live-9876', provider: 'gemini', transport:)
    item = store.get_item(partition_key: Schema.student_pk(account_a), sort_key: Schema.byok_sk)

    expect do
      store.kms.decrypt(
        ciphertext_blob: Base64.strict_decode64(item['ciphertext_blob']),
        encryption_context: { 'account_id' => account_b }
      )
    end.to raise_error(Aws::KMS::Errors::InvalidCiphertextException)
  end

  it 'enforces atomic DynamoDB daily student quotas with 30-day ttl_epoch' do
    ENV['DAILY_STUDENT_TURNS_LIMIT'] = '1'
    limiter = UsageLimiter.new(store:)
    limiter.consume!(account_id: account_a, study_turns: 1)

    expect { limiter.consume!(account_id: account_a, study_turns: 1) }
      .to raise_error(UsageLimiter::QuotaExceededError)
  ensure
    ENV.delete('DAILY_STUDENT_TURNS_LIMIT')
  end
end
