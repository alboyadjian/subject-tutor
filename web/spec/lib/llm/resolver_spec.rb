# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/llm'

RSpec.describe LLM::Resolver do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:kms_client) { instance_spy(Aws::KMS::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, kms: kms_client, table_name: 'st-test') }
  let(:transport) { instance_double(LLM::HttpTransport) }
  let(:get_resp) { Struct.new(:item) }
  let(:decrypt_resp) { Struct.new(:plaintext) }

  describe '.for_student' do
    it 'returns an unthrottled BYOK adapter when a BYOK key is configured' do
      allow(dynamodb_client).to receive(:get_item).and_return(
        get_resp.new({
                       'ciphertext_blob' => Base64.strict_encode64('cipher'),
                       'model_override' => 'gpt-4o',
                       'provider' => 'openai'
                     })
      )
      allow(kms_client).to receive(:decrypt).and_return(decrypt_resp.new('sk-byok-1234'))

      resolved = described_class.for_student('google_1', store:, transport:)

      expect([resolved.class, resolved.model]).to eq([LLM::OpenAIAdapter, 'gpt-4o'])
    end

    it 'uses gemini-3.5-flash-lite for study turns and gemini-4-hydrogen for ingestion' do
      ENV['GEMINI_API_KEY'] = 'op-gem-key'
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(nil))

      study_turn = described_class.for_student('google_1', operation: :study_turn, store:,
                                                           transport:)
      extraction = described_class.for_student('google_1', operation: :extraction, store:,
                                                           transport:)
      ingestion = described_class.for_student('google_1', operation: :ingestion, store:,
                                                          transport:)

      expect([study_turn.class, study_turn.model, extraction.operation, extraction.model,
              ingestion.model]).to eq(
                [LLM::RateLimitedProvider, 'gemini-3.5-flash-lite', :extraction,
                 'gemini-3.5-flash-lite', 'gemini-4-hydrogen']
              )
    ensure
      ENV.delete('GEMINI_API_KEY')
    end
  end
end
