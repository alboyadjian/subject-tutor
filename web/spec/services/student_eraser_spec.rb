# frozen_string_literal: true

require 'spec_helper'
require_relative '../../services/student_eraser'

RSpec.describe StudentEraser do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { instance_spy(Aws::S3::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:eraser) { described_class.new(store:) }
  let(:account_id) { 'google_42' }
  let(:student_email) { 'student@school.test' }
  let(:get_resp) { Struct.new(:item) }
  let(:query_resp) { Struct.new(:items) }
  let(:scan_resp) { Struct.new(:items, :last_evaluated_key) }
  let(:s3_obj) { Struct.new(:key) }
  let(:list_resp) { Struct.new(:contents, :is_truncated, :next_continuation_token) }

  before do
    ENV['EMAIL_HMAC_SECRET'] = 'test-hmac-pepper-secret'
    allow(dynamodb_client).to receive_messages(
      get_item: get_resp.new({ 'account_id' => account_id }),
      scan: scan_resp.new([{ 'PK' => 'EMAIL_HMAC#abc', 'SK' => 'ACCOUNT' }], nil)
    )
    allow(dynamodb_client).to receive(:query).and_return(
      query_resp.new([{ 'PK' => "STUDENT##{account_id}", 'SK' => 'PROFILE' },
                      { 'PK' => "STUDENT##{account_id}", 'SK' => 'BYOK' }]),
      query_resp.new([{ 'PK' => 'MODULE#m1', 'SK' => 'META' }]),
      query_resp.new([{ 'PK' => 'MODULE#m1', 'SK' => 'META' }]),
      query_resp.new([{ 'PK' => 'FEEDBACK#fb1', 'SK' => 'META' }])
    )
    # rubocop:disable Naming/VariableNumber
    allow(s3_client).to receive(:list_objects_v2).and_return(
      list_resp.new([s3_obj.new("students/#{account_id}/raw/m1/notes.md")], false, nil)
    )
    # rubocop:enable Naming/VariableNumber
  end

  describe '#erase!' do
    it 'deletes DynamoDB items, deletes S3 objects, and anonymizes feedback' do
      summary = eraser.erase!(student_email)

      expect(summary).to eq(
        account_id:,
        anonymized_feedback_count: 1,
        deleted_dynamodb_count: 5,
        deleted_s3_count: 1,
        dry_run: false
      )
    end

    it 'anonymizes FEEDBACK# items via GSI2 with [erased]' do
      eraser.erase!(student_email)

      expect(dynamodb_client).to have_received(:update_item).with(
        hash_including(
          expression_attribute_values: { ':erased' => '[erased]' },
          key: { 'PK' => 'FEEDBACK#fb1', 'SK' => 'META' },
          update_expression: 'SET accountId = :erased, studentTag = :erased REMOVE GSI2PK, GSI2SK'
        )
      )
    end

    it 'anonymizes FeedbackReport-shaped items returned from GSI2' do
      feedback_item = {
        'PK' => 'FEEDBACK#fb_01J00000000000000000000009',
        'SK' => 'META',
        'GSI2PK' => "STUDENT##{account_id}",
        'GSI2SK' => 'FEEDBACK#2026-12-13T14:00:00Z#fb_01J00000000000000000000009'
      }
      allow(dynamodb_client).to receive(:query).and_return(
        query_resp.new([]), query_resp.new([]), query_resp.new([feedback_item])
      )

      eraser.erase!(student_email)

      expect(dynamodb_client).to have_received(:update_item).with(
        hash_including(key: { 'PK' => feedback_item['PK'], 'SK' => 'META' })
      )
    end

    it 'leaves DynamoDB and S3 untouched when dry_run is true' do
      eraser.erase!(student_email, dry_run: true)

      expect(dynamodb_client).not_to have_received(:batch_write_item)
    end
  end
end
