# frozen_string_literal: true

require 'spec_helper'
require_relative '../../models/feedback_report'

RSpec.describe FeedbackReport do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, table_name: 'st-test') }
  let(:now) { Time.utc(2026, 12, 13, 14, 30, 0) }
  let(:repo) { described_class.new(clock: -> { now }, store:) }
  let(:update_resp) { Struct.new(:attributes) }
  let(:get_resp) { Struct.new(:item) }
  let(:query_resp) { Struct.new(:items) }

  before do
    ENV['EMAIL_HMAC_SECRET'] = 'test-hmac-pepper-secret'
    allow(dynamodb_client).to receive(:update_item).and_return(update_resp.new({ 'count' => 1 }))
  end

  describe '#submit!' do
    it 'rejects blank messages' do
      expect { repo.submit!(message: "   \n ") }.to raise_error(FeedbackReport::ValidationError)
    end

    it 'rejects messages longer than 2,000 characters' do
      expect { repo.submit!(message: 'x' * 2001) }.to raise_error(FeedbackReport::ValidationError)
    end

    it 'persists authenticated reports with GSI1 and GSI2 keys and no screenContext when omitted' do
      record = repo.submit!(
        account_id: 'google_42', message: 'Fraction step unclear', student_tag: 'SA'
      )

      expect(record).to include(
        'GSI1PK' => 'FEEDBACK_STATUS#unaddressed',
        'GSI2PK' => 'STUDENT#google_42',
        'accountId' => 'google_42',
        'status' => 'unaddressed',
        'studentTag' => 'SA'
      ).and(satisfy { |item| !item.key?('screenContext') && item['PK'].start_with?('FEEDBACK#') })
    end

    it 'persists anonymous reports without GSI2 keys' do
      record = repo.submit!(client_ip: '203.0.113.9', message: 'Cannot sign in')

      expect([record['accountId'], record.key?('GSI2PK')]).to eq(['anonymous', false])
    end

    it 'rate-limits anonymous reports by HMAC-hashed IP' do
      repo.submit!(client_ip: '203.0.113.9', message: 'Cannot sign in')
      expected_sk = "RATE_LIMIT#FEEDBACK#IP_HMAC##{Allowlist.digest('203.0.113.9')}#2026121314"

      expect(dynamodb_client).to have_received(:update_item).with(
        hash_including(key: { 'PK' => 'META', 'SK' => expected_sk })
      )
    end

    it 'truncates oversized screenContext items to stay within 32 KB' do
      oversized = {
        'appVersion' => 'main@abc',
        'items' => { 'passage' => 'w' * 40_000 },
        'path' => '/study',
        'viewport' => { 'height' => 800, 'width' => 1200 }
      }

      record = repo.submit!(message: 'Too long', screen_context: oversized)
      bytes = JSON.generate(record['screenContext']).bytesize
      passage = record['screenContext']['items']['passage']

      expect([bytes <= 32 * 1024, passage.end_with?('[truncated]')]).to eq([true, true])
    end

    it 'strips forbidden PII keys from screenContext items before DynamoDB write' do
      context_with_pii = { 'items' => { 'email' => 'leak@example.com', 'prompt' => 'Safe text' } }

      record = repo.submit!(message: 'Check context', screen_context: context_with_pii)

      expect(record['screenContext']['items']).to eq('prompt' => 'Safe text')
    end

    it 'raises RateLimitError when hourly counter exceeds 10' do
      allow(dynamodb_client).to receive(:update_item).and_return(update_resp.new({ 'count' => 11 }))

      expect { repo.submit!(account_id: 'google_42', message: 'Spam') }
        .to raise_error(FeedbackReport::RateLimitError)
    end
  end

  describe '#list' do
    it 'queries GSI1 oldest-first for the requested status' do
      response = query_resp.new([{ 'feedbackId' => 'fb_1' }])
      allow(dynamodb_client).to receive(:query).and_return(response)

      expect(repo.list(status: 'unaddressed')).to eq([{ 'feedbackId' => 'fb_1' }])
    end
  end

  describe '#resolve! and #dismiss!' do
    before do
      allow(dynamodb_client).to receive(:get_item).and_return(
        get_resp.new({ 'PK' => 'FEEDBACK#fb_1', 'SK' => 'META', 'feedbackId' => 'fb_1' })
      )
    end

    it 'transitions a report to triaged with githubIssueNumber' do
      repo.resolve!('fb_1', issue_number: 42, note: 'Linked')

      expect(dynamodb_client).to have_received(:update_item).with(
        hash_including(
          expression_attribute_names: { '#status' => 'status' },
          expression_attribute_values: hash_including(
            ':gsi1pk' => 'FEEDBACK_STATUS#triaged',
            ':issue_number' => 42,
            ':status' => 'triaged'
          )
        )
      )
    end

    it 'transitions a report to dismissed with dismissReason' do
      repo.dismiss!('fb_1', reason: 'duplicate')

      expect(dynamodb_client).to have_received(:update_item).with(
        hash_including(
          expression_attribute_values: hash_including(
            ':gsi1pk' => 'FEEDBACK_STATUS#dismissed',
            ':reason' => 'duplicate',
            ':status' => 'dismissed'
          )
        )
      )
    end
  end
end
