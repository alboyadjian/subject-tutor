# frozen_string_literal: true

require 'spec_helper'
require_relative '../../models/concept_map'

RSpec.describe ConceptMap do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, table_name: 'st-test') }
  let(:repo) { described_class.new(store:) }
  let(:get_resp) { Struct.new(:item) }

  it 'raises FrozenError when saving over a frozen ConceptMap' do
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new({ 'frozen' => true }))

    expect { repo.save!('m1', { 'nodes' => [] }) }.to raise_error(ConceptMap::FrozenError)
  end

  it 'updates node tiers and freezes CONCEPT_MAP#v1' do
    existing = {
      'frozen' => false,
      'nodes' => [{ 'concept_id' => 'c1', 'tier' => 'core' },
                  { 'concept_id' => 'c2', 'tier' => 'core' }]
    }
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(existing))

    frozen = repo.freeze_and_update_tiers!('m1', core_ids: ['c1'])

    expect([frozen['frozen'], frozen['nodes'].map do |n|
      n['tier']
    end]).to eq([true, %w[core enrichment]])
  end
end
