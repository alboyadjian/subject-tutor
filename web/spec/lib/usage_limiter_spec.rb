# frozen_string_literal: true

require 'spec_helper'
require_relative '../../lib/usage_limiter'

RSpec.describe UsageLimiter do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, table_name: 'st-test') }
  let(:now) { Time.utc(2026, 12, 14, 15, 0, 0) }
  let(:limiter) { described_class.new(clock: -> { now }, store:) }
  let(:update_resp) { Struct.new(:attributes) }

  describe '#consume!' do
    it 'bypasses shared-key quotas when byok is true' do
      result = limiter.consume!(account_id: 'google_1', byok: true, study_turns: 1)

      expect([result[:bypassed], dynamodb_client]).to satisfy do |bypassed, db|
        bypassed == true && !db.nil?
      end
    end

    it 'raises QuotaExceededError when student daily study_turns limit is exceeded' do
      allow(dynamodb_client).to receive(:update_item).and_return(
        update_resp.new({ 'study_turns' => 151 }),
        update_resp.new({ 'study_turns' => 151 })
      )

      expect { limiter.consume!(account_id: 'google_1', study_turns: 1) }
        .to raise_error(UsageLimiter::QuotaExceededError, /Settings/)
    end

    it 'raises QuotaExceededError when global daily limit is exceeded' do
      allow(dynamodb_client).to receive(:update_item).and_return(
        update_resp.new({ 'study_turns' => 1 }),
        update_resp.new({ 'study_turns' => 5_001 })
      )

      expect { limiter.consume!(account_id: 'google_1', study_turns: 1) }
        .to raise_error(UsageLimiter::QuotaExceededError, /breather/)
    end
  end
end
