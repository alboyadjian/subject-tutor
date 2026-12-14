# frozen_string_literal: true

require 'json'
require 'spec_helper'
require 'stringio'
require_relative '../../services/shared_module_forker'

RSpec.describe SharedModuleForker do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { instance_spy(Aws::S3::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:get_resp) { Struct.new(:item) }
  let(:query_resp) { Struct.new(:items) }
  let(:s3_body_resp) { Struct.new(:body) }

  let(:source_mod) do
    { 'domain' => 'humanities', 'module_id' => 'mod_src', 'owner_account_id' => 'google_101',
      'shared' => true, 'stage' => 'diagnostic', 'subject_id' => 'sub_1', 'title' => 'Egypt' }
  end

  let(:source_mat) do
    { 'bundle_s3_key' => 'students/google_101/modules/mod_src/normalized/mat1/bundle.json',
      'byte_size' => 120, 'created_at' => '2026-12-14T10:00:00Z', 'filename' => 'slides.pptx',
      'ingestion_status' => 'ingested', 'material_id' => 'mat1', 'mime_type' => 'application/pdf',
      'raw_s3_key' => 'students/google_101/modules/mod_src/raw/mat1/slides.pptx',
      'role' => 'slide_deck', 'total_units' => 1 }
  end

  let(:source_bundle) do
    asset_key = 'students/google_101/modules/mod_src/normalized/mat1/assets/img.png'
    { 'units' => [{ 'asset_keys' => [asset_key], 'markdown' => 'Pyramids',
                    'skip_assessment' => false }], 'vision_calls' => 1 }
  end

  let(:source_map) do
    { 'edges' => [], 'frozen' => true,
      'nodes' => [{ 'concept_id' => 'c1', 'kind' => 'concept', 'summary' => 'Nile',
                    'tier' => 'core', 'title' => 'Nile' }],
      'source_notes' => [], 'worksheet_problems' => [] }
  end

  describe '.available_for_student' do
    it 'excludes modules owned by the student or already forked' do
      shared_list = [source_mod, { 'module_id' => 'mod_other', 'owner_account_id' => 'google_303' }]
      owned = [{ 'module_id' => 'mod_mine', 'source_module_id' => 'mod_src' }]
      allow(dynamodb_client).to receive(:query).and_return(query_resp.new(shared_list))

      available = described_class.available_for_student(store:, owned_modules: owned)

      expect(available.map { |m| m['module_id'] }).to eq(['mod_other'])
    end
  end

  describe '#join!' do
    it 'forks materials, rewrites asset_keys, and copies ConceptMap unfrozen' do
      allow(dynamodb_client).to receive(:get_item).and_return(
        get_resp.new(source_mod), get_resp.new(source_map), get_resp.new(nil)
      )
      allow(dynamodb_client).to receive(:query).and_return(
        query_resp.new([]), query_resp.new([source_mat])
      )
      allow(s3_client).to receive(:get_object).and_return(
        s3_body_resp.new(StringIO.new(JSON.generate(source_bundle)))
      )

      joined = described_class.new(store:).join!(account_id: 'google_202',
                                                 source_module_id: 'mod_src')

      expect([joined['owner_account_id'], joined['source_module_id'], joined['stage'],
              joined['shared']]).to eq(['google_202', 'mod_src', 'reviewing_map', false])
    end

    it 'writes rewritten bundle asset_keys under the joining student S3 prefix' do
      allow(dynamodb_client).to receive(:get_item).and_return(
        get_resp.new(source_mod), get_resp.new(source_map), get_resp.new(nil)
      )
      allow(dynamodb_client).to receive(:query).and_return(
        query_resp.new([]), query_resp.new([source_mat])
      )
      allow(s3_client).to receive(:get_object).and_return(
        s3_body_resp.new(StringIO.new(JSON.generate(source_bundle)))
      )
      put_bodies = []
      allow(s3_client).to receive(:put_object) { |**args| put_bodies << args[:body] }

      joined = described_class.new(store:).join!(account_id: 'google_202',
                                                 source_module_id: 'mod_src')
      written = JSON.parse(put_bodies.first)

      expect(written.dig('units', 0, 'asset_keys')).to eq(
        ["students/google_202/modules/#{joined['module_id']}/normalized/mat1/assets/img.png"]
      )
    end

    it 'returns existing personal fork without duplicating when called twice' do
      existing = { 'module_id' => 'mod_existing', 'owner_account_id' => 'google_202',
                   'source_module_id' => 'mod_src', 'stage' => 'diagnostic' }
      allow(dynamodb_client).to receive_messages(
        get_item: get_resp.new(source_mod), query: query_resp.new([existing])
      )

      result = described_class.new(store:).join!(account_id: 'google_202',
                                                 source_module_id: 'mod_src')

      expect(result).to eq(existing)
    end

    it 'raises ForbiddenError when the module is not shared' do
      private_mod = source_mod.merge('shared' => false)
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(private_mod))

      expect do
        described_class.new(store:).join!(account_id: 'google_202', source_module_id: 'mod_src')
      end.to raise_error(LearningModule::ForbiddenError)
    end
  end
end
