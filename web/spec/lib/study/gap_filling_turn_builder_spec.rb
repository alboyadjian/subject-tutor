# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/study/gap_filling_turn_builder'

RSpec.describe Study::GapFillingTurnBuilder do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: nil, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:provider) { instance_double(LLM::GeminiAdapter) }
  let(:builder) { described_class.new(store:, provider:) }
  let(:maths_mod) { { 'domain' => 'maths', 'module_id' => 'm1' } }
  let(:history_mod) { { 'domain' => 'humanities', 'module_id' => 'm2' } }
  let(:concept_map) do
    {
      'edges' => [],
      'nodes' => [
        { 'concept_id' => 'add', 'kind' => 'procedure', 'reference_answer' =>
          'Rename both fractions over a common denominator, then add numerators.',
          'summary' => 'Adding unlike fractions', 'tier' => 'core', 'title' => 'Adding Fractions' },
        { 'concept_id' => 'src', 'kind' => 'skill', 'summary' => 'Evaluating sources',
          'tier' => 'core', 'title' => 'Source Limitations' }
      ],
      'worksheet_problems' => [
        { 'concept_id' => 'add', 'expression' => '3/8 + 1/4', 'problem_id' => 'w1',
          'prompt' => 'Work out 3/8 + 1/4.', 'verified' => true }
      ]
    }
  end
  let(:prompts_sent) { [] }

  def stub_llm(data)
    allow(provider).to receive(:complete_json) do |**args|
      prompts_sent << args[:messages].first[:content]
      LLM::Response.new(data:, model: 'gemini', provider: 'gemini', text: '{}', usage: {})
    end
  end

  before { allow(dynamodb_client).to receive(:query).and_return(Struct.new(:items).new([])) }

  it 'appends the Ruby-checked answer to a maths worked example' do
    stub_llm('content_markdown' => 'Why it works...', 'example_expression' => '2/3 + 1/6')
    step = { 'concept_id' => 'add', 'substage' => 'worked_example', 'turn_kind' => 'teach' }

    turn = builder.build(mod: maths_mod, step:, concept_map:)

    expect(turn['prompt_markdown']).to end_with('`2/3 + 1/6` = **5/6**')
  end

  it 'reuses the student worksheet problem for independent practice without the model' do
    allow(provider).to receive(:complete_json)
    step = { 'concept_id' => 'add', 'problem_id' => 'w1', 'substage' => 'practice',
             'turn_kind' => 'practice' }

    turn = builder.build(mod: maths_mod, step:, concept_map:)

    expect([turn['prompt_markdown'], turn['problem_expression']]).to eq(
      ['Work out 3/8 + 1/4.', '3/8 + 1/4']
    )
  end

  it 'keeps the reference answer out of a readiness prompt and its model request' do
    leak = 'Rename both fractions over a common denominator, then add numerators.'
    stub_llm('problem_expression' => '1/3 + 1/6', 'prompt_markdown' => "Hint: #{leak}")
    step = { 'concept_id' => 'add', 'substage' => 'readiness_check',
             'turn_kind' => 'readiness_check' }

    turn = builder.build(mod: maths_mod, step:, concept_map:)

    expect([turn['prompt_markdown'].include?(leak), prompts_sent.first.include?(leak)]).to eq(
      [false, false]
    )
  end

  it 'drops a model-written maths expression that will not parse' do
    stub_llm('problem_expression' => 'three eighths plus', 'prompt_markdown' => 'Add them.')
    step = { 'concept_id' => 'add', 'substage' => 'practice', 'turn_kind' => 'practice' }

    turn = builder.build(mod: maths_mod, step:, concept_map:)

    expect(turn['problem_expression']).to be_nil
  end

  it 'teaches command terms on a humanities skill node' do
    stub_llm('content_markdown' => 'Describe means...')
    step = { 'concept_id' => 'src', 'substage' => 'terminology', 'turn_kind' => 'teach' }

    builder.build(mod: history_mod, step:, concept_map:)

    expect(prompts_sent.first).to include('Describe, Explain, Infer and Evaluate')
  end

  it 'omits source_excerpt from maths schema and clears any returned excerpt' do
    schemas = []
    allow(provider).to receive(:complete_json) do |**args|
      schemas << args[:schema]
      LLM::Response.new(
        data: { 'problem_expression' => '1/4 + 1/2', 'prompt_markdown' => 'Add 1/4 and 1/2.',
                'source_excerpt' => 'Extra problem' },
        model: 'gemini', provider: 'gemini', text: '{}', usage: {}
      )
    end
    step = { 'concept_id' => 'add', 'substage' => 'practice', 'turn_kind' => 'practice' }

    turn = builder.build(mod: maths_mod, step:, concept_map:)

    expect([schemas.first['properties'].key?('source_excerpt'),
            turn['source_excerpt']]).to eq([false, ''])
  end

  it 'preserves source_excerpt on humanities skill practice turns' do
    schemas = []
    allow(provider).to receive(:complete_json) do |**args|
      schemas << args[:schema]
      LLM::Response.new(
        data: { 'prompt_markdown' => 'Evaluate this source.', 'source_excerpt' => 'Diary, 1642.' },
        model: 'gemini', provider: 'gemini', text: '{}', usage: {}
      )
    end
    step = { 'concept_id' => 'src', 'substage' => 'practice', 'turn_kind' => 'practice' }

    turn = builder.build(mod: history_mod, step:, concept_map:)

    expect([schemas.first['properties'].key?('source_excerpt'),
            turn['source_excerpt']]).to eq([true, 'Diary, 1642.'])
  end
end
