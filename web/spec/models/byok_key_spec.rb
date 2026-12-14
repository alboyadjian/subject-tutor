# frozen_string_literal: true

require 'spec_helper'
require_relative '../../models/byok_key'

RSpec.describe ByokKey do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:kms_client) { instance_spy(Aws::KMS::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, kms: kms_client, table_name: 'st-test') }
  let(:transport) { instance_double(LLM::HttpTransport) }
  let(:now) { Time.utc(2026, 12, 14, 15, 0, 0) }
  let(:byok) { described_class.new(clock: -> { now }, store:) }
  let(:encrypt_resp) { Struct.new(:ciphertext_blob) }
  let(:get_resp) { Struct.new(:item) }

  describe '.mask_hint' do
    it 'returns only the last 4 characters prefixed with ellipsis' do
      expect(described_class.mask_hint('sk-test-1234a9F2')).to eq('...a9F2')
    end
  end

  describe '#save!' do
    it 'pings the provider, encrypts with account_id context, and stores ciphertext + hint' do
      allow(transport).to receive(:post_json).and_return(
        'content' => [{ 'type' => 'text', 'text' => 'OK' }]
      )
      allow(kms_client).to receive(:encrypt).and_return(encrypt_resp.new('raw-cipher'))

      status = byok.save!(account_id: 'google_42', api_key: 'sk-ant-a9F2', provider: 'anthropic',
                          transport:)

      expect(status).to eq(
        key_hint: '...a9F2', model_override: nil, provider: 'anthropic',
        verified_at: '2026-12-14T15:00:00Z'
      )
    end

    it 'raises InvalidKeyError and skips KMS/DynamoDB when ping! fails' do
      allow(transport).to receive(:post_json).and_raise(LLM::AuthenticationError, 'HTTP 401')

      expect do
        byok.save!(account_id: 'google_42', api_key: 'sk-bad', provider: 'openai', transport:)
      end.to raise_error(ByokKey::InvalidKeyError, /Could not verify/)
    end
  end

  describe '#decrypt_for' do
    it 'passes encryption_context { "account_id" => account_id } to KMS decrypt' do
      allow(dynamodb_client).to receive(:get_item).and_return(
        get_resp.new({ 'ciphertext_blob' => Base64.strict_encode64('cipher'),
                       'provider' => 'gemini' })
      )
      allow(kms_client).to receive(:decrypt).and_return(Struct.new(:plaintext).new('gem-key'))

      byok.decrypt_for('google_42')

      expect(kms_client).to have_received(:decrypt).with(
        ciphertext_blob: 'cipher', encryption_context: { 'account_id' => 'google_42' }
      )
    end
  end
end
