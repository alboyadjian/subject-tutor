# frozen_string_literal: true

require 'spec_helper'

RSpec.describe StudySession do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { instance_spy(Aws::S3::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:repo) { described_class.new(store:) }

  it 'saves and finds TURN#active for mid-session resume' do
    saved = repo.save!('mod_1', { 'phase' => 'diagnostic', 'step_number' => 2 })

    expect([saved['PK'], saved['SK'], saved['step_number']]).to eq(
      ['MODULE#mod_1', 'TURN#active', 2]
    )
  end

  it 'deletes TURN#active on clear!' do
    repo.clear!('mod_1')

    expect(dynamodb_client).to have_received(:delete_item).with(
      key: { 'PK' => 'MODULE#mod_1', 'SK' => 'TURN#active' },
      table_name: 'st-test'
    )
  end
end
