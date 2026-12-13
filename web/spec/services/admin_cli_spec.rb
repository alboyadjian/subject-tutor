# frozen_string_literal: true

require 'spec_helper'
require 'stringio'
require 'tempfile'
require_relative '../../services/admin_cli'

RSpec.describe AdminCli do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { instance_spy(Aws::S3::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:output) { StringIO.new }
  let(:get_resp) { Struct.new(:item) }

  before { ENV['EMAIL_HMAC_SECRET'] = 'test-hmac-pepper-secret' }

  describe '#run' do
    it 'syncs an allowlist file and exits 0 without printing plaintext emails' do
      allow(dynamodb_client).to receive(:get_item).and_return(
        get_resp.new({ 'domain_hmacs' => ['a' * 64], 'email_hmacs' => ['b' * 64] })
      )
      Tempfile.create('allowlist') do |file|
        file.write("op@example.org\n*@school.example.org\n")
        file.flush
        status = described_class.new(argv: ['allow', 'sync', file.path], io: output, store:).run

        expect([status, output.string.include?('op@example.org')]).to eq([0, false])
      end
    end

    it 'runs erase-student --dry-run and prints summary' do
      query_resp = Struct.new(:items)
      scan_resp = Struct.new(:items, :last_evaluated_key)
      list_resp = Struct.new(:contents, :is_truncated, :next_continuation_token)
      allow(dynamodb_client).to receive_messages(
        get_item: get_resp.new({ 'account_id' => 'google_1' }),
        query: query_resp.new([]),
        scan: scan_resp.new([], nil)
      )
      # rubocop:disable Naming/VariableNumber
      allow(s3_client).to receive(:list_objects_v2).and_return(list_resp.new([], false, nil))
      # rubocop:enable Naming/VariableNumber

      status = described_class.new(
        argv: %w[erase-student student@example.org --dry-run], io: output, store:
      ).run

      expect([status, output.string]).to eq(
        [0, "Erase summary (dry_run=true): account_id=google_1 dynamodb=2 s3=0 feedback=0\n"]
      )
    end
  end
end
