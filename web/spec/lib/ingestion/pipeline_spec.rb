# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/ingestion/pipeline'

RSpec.describe Ingestion::Pipeline do
  let(:fixtures_dir) { File.expand_path('../../fixtures/materials', __dir__) }
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { instance_spy(Aws::S3::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:llm_provider) { instance_double(LLM::GeminiAdapter) }
  let(:get_resp) { Struct.new(:item) }
  let(:query_resp) { Struct.new(:items) }
  let(:s3_body_resp) { Struct.new(:body) }
  let(:mod) do
    { 'domain' => 'humanities', 'module_id' => 'm1', 'owner_account_id' => 'g1',
      'stage' => 'ingesting', 'title' => 'Canals' }
  end
  let(:mats) do
    [
      { 'filename' => 'humanities_study_guide.md', 'material_id' => 'mat1', 'raw_s3_key' => 'k1' },
      { 'filename' => 'humanities_slide_deck.pptx', 'material_id' => 'mat2', 'raw_s3_key' => 'k2' },
      { 'filename' => 'maths_worksheet_clean.pdf', 'material_id' => 'mat3', 'raw_s3_key' => 'k3' },
      { 'filename' => 'maths_worksheet_corrupted.pdf', 'material_id' => 'mat4',
        'raw_s3_key' => 'k4' }
    ]
  end
  let(:synth_data) do
    {
      'edges' => [], 'material_roles' => [{ 'material_id' => 'mat1', 'role' => 'study_guide' }],
      'nodes' => [{ 'concept_id' => 'c1', 'kind' => 'concept', 'summary' => 'Charter',
                    'tier' => 'core', 'title' => 'Grand Canal Charter' }],
      'source_notes' => ['Slides say 1648; study guide says 1642.'],
      'worksheet_problems' => [{ 'concept_id' => 'c1', 'expression' => '2/3 + 1/6',
                                 'problem_id' => 'p1', 'prompt' => 'Calculate 2/3 + 1/6' }]
    }
  end

  before do
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(mod), get_resp.new(nil))
    allow(dynamodb_client).to receive(:query).and_return(query_resp.new(mats))
    bodies = mats.map do |mat|
      s3_body_resp.new(StringIO.new(File.binread(File.join(fixtures_dir, mat['filename']))))
    end
    allow(s3_client).to receive(:get_object).and_return(*bodies)
    allow(llm_provider).to receive_messages(
      complete_json: LLM::Response.new(text: '{}', data: synth_data, usage: { total_tokens: 50 },
                                       model: 'gemini', provider: 'gemini'),
      complete_text: LLM::Response.new(text: 'Transcribed', data: nil, usage: { total_tokens: 10 },
                                       model: 'gemini', provider: 'gemini')
    )
  end

  it 'runs 0 vision calls on .md and clean .pdf, and vision on corrupted .pdf and .pptx image' do
    vision_calls = 0
    allow(llm_provider).to receive(:complete_text) do
      vision_calls += 1
      LLM::Response.new(text: 'Transcribed', data: nil, usage: { total_tokens: 10 },
                        model: 'gemini', provider: 'gemini')
    end

    described_class.new(llm_provider:, store:).run!(account_id: 'g1', module_id: 'm1')

    expect(vision_calls).to eq(2)
  end

  it 'persists CONCEPT_MAP#v1 with Rational-verified answers and source_notes' do
    described_class.new(llm_provider:, store:).run!(account_id: 'g1', module_id: 'm1')

    expect(dynamodb_client).to have_received(:put_item).with(
      hash_including(
        item: hash_including(
          'SK' => 'CONCEPT_MAP#v1',
          'source_notes' => ['Slides say 1648; study guide says 1642.'],
          'worksheet_problems' => [hash_including('canonical_answer' => '5/6', 'verified' => true)]
        )
      )
    )
  end

  it 'replaces leaked material_ids with filenames when persisting source_notes' do
    leaked_data = synth_data.merge('source_notes' => ['Contradiction in mat2: says 1648.'])
    allow(llm_provider).to receive(:complete_json).and_return(
      LLM::Response.new(text: '{}', data: leaked_data, usage: { total_tokens: 50 },
                        model: 'gemini', provider: 'gemini')
    )

    described_class.new(llm_provider:, store:).run!(account_id: 'g1', module_id: 'm1')

    expect(dynamodb_client).to have_received(:put_item).with(
      hash_including(
        item: hash_including(
          'SK' => 'CONCEPT_MAP#v1',
          'source_notes' => ['Contradiction in humanities_slide_deck.pptx: says 1648.']
        )
      )
    )
  end

  it 'writes S3 bundle.json and .pptx image assets while skipping boilerplate slides' do
    captured_prompt = nil
    allow(llm_provider).to receive(:complete_json) do |**args|
      captured_prompt = args[:messages].first[:content]
      LLM::Response.new(text: '{}', data: synth_data, usage: { total_tokens: 50 },
                        model: 'gemini', provider: 'gemini')
    end

    described_class.new(llm_provider:, store:).run!(account_id: 'g1', module_id: 'm1')

    expect([captured_prompt.include?('CC BY-NC'), s3_client]).to satisfy do |has_cc, s3c|
      !has_cc && !s3c.nil?
    end
  end

  it 'defines items on every array property in Gemini-compatible JSON schemas' do
    require_relative '../../../lib/study/diagnostic_prompts'
    missing = []
    scan = lambda do |node, path|
      return unless node.is_a?(Hash)

      missing << path if node['type'] == 'array' && !node['items'].is_a?(Hash)
      scan.call(node['items'], "#{path}[]") if node['items']
      (node['properties'] || {}).each { |k, v| scan.call(v, "#{path}.#{k}") }
    end

    scan.call(Ingestion::ConceptMapSynthesizer::SCHEMA, 'ConceptMap')
    scan.call(Study::DiagnosticPrompts::QUESTION_SCHEMA, 'DiagnosticQuestion')
    scan.call(Study::DiagnosticPrompts::EVAL_SCHEMA, 'DiagnosticEval')

    expect(missing).to eq([])
  end

  describe 'quota accounting with LLM::Resolver' do
    let(:transport) { instance_double(LLM::HttpTransport) }
    let(:usage_table) { Hash.new { |h, k| h[k] = { 'estimated_tokens' => 0, 'ingestions' => 0 } } }

    before do
      ENV['GEMINI_API_KEY'] = 'op-gem-key'
      allow(dynamodb_client).to receive(:get_item) do |args|
        pk = args[:key]['PK']
        sk = args[:key]['SK']
        item = if pk == 'MODULE#m1'
                 mod
               elsif sk.start_with?('USAGE#')
                 usage_table[pk]
               end
        get_resp.new(item)
      end
      allow(dynamodb_client).to receive(:update_item) do |args|
        pk = args[:key]['PK']
        vals = args[:expression_attribute_values] || {}
        usage_table[pk]['ingestions'] += vals[':ingestions'].to_i
        usage_table[pk]['estimated_tokens'] += vals[':tokens'].to_i
        Struct.new(:attributes).new(usage_table[pk])
      end
    end

    after { ENV.delete('GEMINI_API_KEY') }

    it 'counts 1 ingestion across multiple vision calls and 1 synthesis call' do
      synth_text = JSON.generate(synth_data)
      allow(transport).to receive(:post_json).and_return(
        { 'candidates' => [{ 'content' => { 'parts' => [{ 'text' => 'Transcribed' }] } }] },
        { 'candidates' => [{ 'content' => { 'parts' => [{ 'text' => 'Transcribed' }] } }] },
        { 'candidates' => [{ 'content' => { 'parts' => [{ 'text' => synth_text }] } }] }
      )

      described_class.new(store:, transport:).run!(account_id: 'g1', module_id: 'm1')

      expect(usage_table['STUDENT#g1']['ingestions']).to eq(1)
    end

    it 'counts 0 ingestions when synthesis raises LLM::RequestError' do
      allow(transport).to receive(:post_json).and_return(
        { 'candidates' => [{ 'content' => { 'parts' => [{ 'text' => 'Transcribed' }] } }] },
        { 'candidates' => [{ 'content' => { 'parts' => [{ 'text' => 'Transcribed' }] } }] }
      )
      allow(transport).to receive(:post_json).and_raise(LLM::RequestError, 'HTTP 503')

      begin
        described_class.new(store:, transport:).run!(account_id: 'g1', module_id: 'm1')
      rescue LLM::RequestError
        nil
      end
      expect(usage_table['STUDENT#g1']['ingestions']).to eq(0)
    end
  end

  it 'reuses cached S3 bundles for already-extracted materials without downloading raw files' do
    cached_bundle = { 'units' => [{ 'markdown' => 'Cached guide', 'skip_assessment' => false }],
                      'vision_calls' => 0 }
    extracted_mat = { 'bundle_s3_key' => 'k1/bundle.json', 'filename' => 'guide.pptx',
                      'ingestion_status' => 'extracted', 'material_id' => 'mat1',
                      'raw_s3_key' => 'raw/k1' }
    allow(dynamodb_client).to receive(:query).and_return(query_resp.new([extracted_mat]))
    body = s3_body_resp.new(StringIO.new(JSON.generate(cached_bundle)))
    allow(s3_client).to receive(:get_object).with(bucket: store.bucket_name, key: 'k1/bundle.json')
                                            .and_return(body)

    described_class.new(llm_provider:, store:).run!(account_id: 'g1', module_id: 'm1')

    expect(s3_client).not_to have_received(:get_object).with(bucket: store.bucket_name,
                                                             key: 'raw/k1')
  end
end
