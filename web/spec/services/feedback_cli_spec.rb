# frozen_string_literal: true

require 'spec_helper'
require 'stringio'
require_relative '../../services/feedback_cli'

RSpec.describe FeedbackCli do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, table_name: 'st-test') }
  let(:output) { StringIO.new }
  let(:get_resp) { Struct.new(:item) }
  let(:query_resp) { Struct.new(:items) }
  let(:sample_report) do
    {
      'PK' => 'FEEDBACK#fb_01J00000000000000000000001',
      'SK' => 'META',
      'accountId' => 'google_42',
      'createdAt' => '2026-12-13T14:00:00Z',
      'feedbackId' => 'fb_01J00000000000000000000001',
      'message' => 'Raw student prose: I got stuck on question 2',
      'screenContext' => {
        'appVersion' => 'main@abc123',
        'items' => { 'prompt' => 'Verbatim classroom source text' },
        'path' => '/modules/mod_01J00000000000000000000002/study'
      },
      'status' => 'unaddressed',
      'studentTag' => 'SA'
    }
  end

  describe '#run' do
    it 'lists unaddressed reports oldest-first from GSI1' do
      allow(dynamodb_client).to receive(:query).and_return(query_resp.new([sample_report]))

      status = described_class.new(argv: %w[list], io: output, store:).run

      expect([status, output.string]).to satisfy do |code, text|
        code.zero? && text.include?('fb_01J00000000000000000000001') && text.include?('SA')
      end
    end

    it 'shows full report details including screenContext' do
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(sample_report))

      status = described_class.new(
        argv: %w[show fb_01J00000000000000000000001], io: output, store:
      ).run

      expect([status, output.string]).to satisfy do |code, text|
        code.zero? && text.include?('Verbatim classroom source text')
      end
    end

    it 'promotes a report without leaking raw prose or screenContext into the GitHub issue' do
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(sample_report))
      captured = {}
      issue_creator = ->(body:, title:) { captured.merge!(body:, title:) && 99 }
      argv = ['promote', 'fb_01J00000000000000000000001', '--title', 'Clarify study step',
              '--summary', 'Students hit confusion on step transitions.']

      status = described_class.new(argv:, io: output, issue_creator:, store:).run

      expect([status, captured[:body]]).to satisfy do |code, body|
        code.zero? && body.include?('/modules/:id/study') && body.include?('main@abc123') &&
          !body.include?('Raw student prose') &&
          !body.include?('Verbatim classroom source text') && !body.include?('google_42')
      end
    end

    it 'resolves a report to an existing GitHub issue' do
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(sample_report))

      status = described_class.new(
        argv: %w[resolve fb_01J00000000000000000000001 --issue 42 --note Fixed],
        io: output, store:
      ).run

      expect([status, output.string]).to eq(
        [0, "Resolved fb_01J00000000000000000000001 -> GitHub issue #42 (status=triaged)\n"]
      )
    end

    it 'dismisses a report with a valid reason' do
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(sample_report))

      status = described_class.new(
        argv: %w[dismiss fb_01J00000000000000000000001 --reason noise],
        io: output, store:
      ).run

      expect([status, output.string]).to eq(
        [0, "Dismissed fb_01J00000000000000000000001 (reason=noise, status=dismissed)\n"]
      )
    end
  end
end
