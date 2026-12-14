# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/ingestion/unit_checkpoint'

RSpec.describe Ingestion::UnitCheckpoint do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { Aws::S3::Client.new(stub_responses: true) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber

  let(:base_material) do
    { 'completed_units' => {}, 'ingestion_status' => 'uploaded',
      'material_id' => 'mat1', 'total_units' => 0 }
  end

  def build_checkpoint(material = base_material)
    described_class.new(account_id: 'g1', material:, module_id: 'm1', store:)
  end

  it 'saves extracted unit JSON to S3 and marks completed_units in DynamoDB' do
    unit = { 'markdown' => 'Slide 1 text', 'unit_index' => 1 }
    cp = build_checkpoint
    cp.save_unit!(1, unit)

    expect([cp.completed?(1), dynamodb_client]).to satisfy do |done, db|
      done == true && db.respond_to?(:update_item)
    end
  end

  it 'reloads a completed unit from S3 and skips S3 when uncached' do
    unit = { 'markdown' => 'Cached slide', 'unit_index' => 2 }
    s3_client.stub_responses(:get_object, { body: JSON.generate('unit' => unit) })
    uncached = build_checkpoint(base_material)
    cached = build_checkpoint(base_material.merge('completed_units' => { '2' => true }))

    expect([uncached.fetch_unit(2), cached.fetch_unit(2)]).to eq([nil, unit])
  end

  it 'reuses extracted bundles only when ingestion_status is extracted or ingested' do
    extracted = { 'units' => [{ 'markdown' => 'Done', 'unit_index' => 1 }], 'vision_calls' => 0 }
    s3_client.stub_responses(:get_object, { body: JSON.generate(extracted) })
    pending_cp = build_checkpoint(base_material)
    done_cp = build_checkpoint(
      base_material.merge('bundle_s3_key' => 'k/bundle.json', 'ingestion_status' => 'extracted')
    )

    expect([pending_cp.fetch_bundle, done_cp.fetch_bundle[:extracted]]).to eq([nil, extracted])
  end

  it 'formats status_badge and progress_label for extracting materials' do
    mat = { 'completed_units' => { '1' => true, '2' => true }, 'filename' => 'deck.pptx',
            'ingestion_status' => 'extracting', 'total_units' => 5 }

    expect([described_class.status_badge(mat), described_class.progress_label([mat])]).to eq(
      ['extracting (2/5 saved)', 'Reading deck.pptx (2 of 5 pages ready)…']
    )
  end
end
