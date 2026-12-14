# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/study/diagnostic'

RSpec.describe Study::Diagnostic do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { instance_spy(Aws::S3::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:llm_provider) { instance_double(LLM::GeminiAdapter) }
  let(:get_resp) { Struct.new(:item) }
  let(:query_resp) { Struct.new(:items) }
  let(:service) { described_class.new(llm_provider:, store:) }

  let(:maths_mod) do
    { 'domain' => 'maths', 'module_id' => 'm_math', 'owner_account_id' => 'g1',
      'stage' => 'diagnostic', 'title' => 'Fractions' }
  end
  let(:maths_map) do
    {
      'edges' => [{ 'from' => 'n1', 'relation' => 'prerequisite', 'to' => 'n2' }],
      'nodes' => [
        { 'concept_id' => 'n1', 'grading_rubric' => 'Find common factor', 'kind' => 'procedure',
          'reference_answer' => 'Divide numerator and denominator by GCD', 'summary' => 'Reduce',
          'tier' => 'core', 'title' => 'Simplifying Fractions' },
        { 'concept_id' => 'n2', 'grading_rubric' => 'Common denominator', 'kind' => 'procedure',
          'reference_answer' => 'Convert to common denominator then add numerators',
          'summary' => 'Add fractions', 'tier' => 'core', 'title' => 'Adding Fractions' }
      ],
      'source_notes' => ['Handout says 1648 instead of 1642.']
    }
  end

  let(:maths_pending_session) do
    {
      'current_turn' => { 'concept_id' => 'n2', 'problem_expression' => '1/5 + 2/5',
                          'prompt_markdown' => 'Calculate 1/5 + 2/5', 'require_mixed' => false,
                          'status' => 'pending', 'turn_kind' => 'maths_problem' },
      'phase' => 'diagnostic', 'queue' => [], 'step_number' => 2, 'visited_concept_ids' => ['n2']
    }
  end

  before do
    allow(dynamodb_client).to receive(:query).and_return(query_resp.new([]))
  end

  it 'starts Diagnostic and sanitizes any leaked reference_answer in generated prompts' do
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(nil),
                                                            get_resp.new(maths_map))
    allow(llm_provider).to receive(:complete_json).and_return(
      LLM::Response.new(
        data: { 'prompt_markdown' => 'Why do we divide numerator and denominator by gcd?' },
        model: 'gemini', provider: 'gemini', text: '{}', usage: { total_tokens: 10 }
      )
    )

    session = service.current_or_start!(mod: maths_mod, account_id: 'g1')
    prompt = session.dig('current_turn', 'prompt_markdown')

    expect([session['step_number'], prompt.include?('by gcd')]).to eq([1, false])
  end

  it 'passes deterministic Ruby Rational status to LLM and caps unsimplified at 0.5' do
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(maths_pending_session),
                                                            get_resp.new(maths_map))
    captured_prompt = nil
    allow(llm_provider).to receive(:complete_json) do |**args|
      captured_prompt = args[:messages].first[:content]
      LLM::Response.new(
        data: { 'handout_discrepancy_credited' => false, 'misconception_type' => 'none',
                'rubric_rating' => 1.0, 'tutor_feedback' => 'Almost! Please simplify 6/10.' },
        model: 'gemini', provider: 'gemini', text: '{}', usage: { total_tokens: 20 }
      )
    end
    res = service.submit_answer!(
      mod: maths_mod, account_id: 'g1', student_answer: '6/10', student_working: '3/5 = 6/10'
    )

    expect([res[:evaluation]['maths_check_status'], res[:evaluation]['rubric_rating'],
            captured_prompt.include?('equivalent_unsimplified')]).to eq(
              ['equivalent_unsimplified', 0.5, true]
            )
  end

  it 'handles not_sure without LLM call and steps down to prerequisite node' do
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(maths_pending_session),
                                                            get_resp.new(maths_map))

    res = service.submit_answer!(
      mod: maths_mod, account_id: 'g1', student_answer: '', not_sure: true
    )

    expect([res[:evaluation]['misconception_type'],
            res[:session]['queue'].first['concept_id']]).to eq(%w[not_sure n1])
  end

  it 'never penalizes answers repeating recorded source_notes handout discrepancies' do
    hum_mod = maths_mod.merge('domain' => 'humanities')
    pending_session = {
      'current_turn' => { 'concept_id' => 'n1', 'prompt_markdown' => 'When was the charter?',
                          'status' => 'pending', 'turn_kind' => 'targeted_concept' },
      'phase' => 'diagnostic', 'queue' => [], 'step_number' => 2, 'visited_concept_ids' => []
    }
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(pending_session),
                                                            get_resp.new(maths_map))
    allow(llm_provider).to receive(:complete_json).and_return(
      LLM::Response.new(
        data: { 'handout_discrepancy_credited' => true, 'misconception_type' => 'source_error',
                'rubric_rating' => 0.5, 'tutor_feedback' => 'Slides say 1648 (actually 1642).' },
        model: 'gemini', provider: 'gemini', text: '{}', usage: { total_tokens: 15 }
      )
    )

    res = service.submit_answer!(mod: hum_mod, account_id: 'g1', student_answer: '1648')

    expect(res[:evaluation]['rubric_rating']).to eq(1.0)
  end

  it 'completes diagnostic, updates module score, and clears active TURN#active' do
    evaluated_session = {
      'current_turn' => { 'concept_id' => 'n1', 'status' => 'evaluated' },
      'phase' => 'diagnostic', 'queue' => [], 'step_number' => 2
    }
    masteries = [
      { 'concept_id' => 'n1', 'latest_rating' => 1.0, 'state' => 'secure', 'tier' => 'core' },
      { 'concept_id' => 'n2', 'latest_rating' => 0.0, 'state' => 'gap', 'tier' => 'core' }
    ]
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(evaluated_session),
                                                            get_resp.new(maths_map))
    allow(dynamodb_client).to receive(:query).and_return(query_resp.new(masteries))

    res = service.continue!(mod: maths_mod, account_id: 'g1')

    expect([res[:finished], res[:next_stage], res[:scores][:diagnostic_score]]).to eq(
      [true, 'gap_filling', 50]
    )
  end

  it 'omits source_excerpt from maths_problem schema and clears any returned excerpt' do
    captured = nil
    allow(llm_provider).to receive(:complete_json) do |**args|
      captured = args
      LLM::Response.new(
        data: { 'problem_expression' => '1/2 + 1/4', 'prompt_markdown' => 'Add 1/2 and 1/4.',
                'source_excerpt' => 'Second problem: Add 1/3 and 1/6.' },
        model: 'gemini', provider: 'gemini', text: '{}', usage: {}
      )
    end
    step = { 'concept_id' => 'n2', 'turn_kind' => 'maths_problem' }
    turn = Study::DiagnosticTurnBuilder.new(store:, provider: llm_provider).build(
      mod: maths_mod, step:, concept_map: maths_map
    )

    expect([captured[:schema]['properties'].key?('source_excerpt'),
            captured[:messages].first[:content].include?('ONLY this single problem'),
            turn['source_excerpt']]).to eq([false, true, ''])
  end

  it 'keeps source_excerpt on humanities source_analysis diagnostic turns' do
    captured = nil
    allow(llm_provider).to receive(:complete_json) do |**args|
      captured = args
      LLM::Response.new(
        data: { 'prompt_markdown' => 'What does this show?', 'source_excerpt' => 'Charter 1642.' },
        model: 'gemini', provider: 'gemini', text: '{}', usage: {}
      )
    end
    hum_mod = maths_mod.merge('domain' => 'humanities')
    step = { 'concept_id' => 'n1', 'turn_kind' => 'source_analysis' }
    turn = Study::DiagnosticTurnBuilder.new(store:, provider: llm_provider).build(
      mod: hum_mod, step:, concept_map: maths_map
    )

    expect([captured[:schema]['properties'].key?('source_excerpt'),
            turn['source_excerpt']]).to eq([true, 'Charter 1642.'])
  end
end
