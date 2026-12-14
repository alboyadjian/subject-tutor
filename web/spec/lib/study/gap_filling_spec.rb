# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/study/gap_filling'

RSpec.describe Study::GapFilling do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: nil, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:llm_provider) { instance_double(LLM::GeminiAdapter) }
  let(:service) { described_class.new(llm_provider:, store:) }
  let(:get_resp) { Struct.new(:item) }
  let(:query_resp) { Struct.new(:items) }
  let(:maths_mod) do
    { 'domain' => 'maths', 'module_id' => 'm1', 'owner_account_id' => 'g1',
      'stage' => 'gap_filling', 'title' => 'Fractions' }
  end
  let(:concept_map) do
    {
      'edges' => [{ 'from' => 'base', 'relation' => 'prerequisite', 'to' => 'top' }],
      'nodes' => [{ 'concept_id' => 'top', 'kind' => 'procedure', 'tier' => 'core',
                    'title' => 'Adding Fractions' },
                  { 'concept_id' => 'base', 'kind' => 'procedure', 'tier' => 'core',
                    'title' => 'Equivalent Fractions' }],
      'worksheet_problems' => [{ 'concept_id' => 'top', 'expression' => '3/8 + 1/4',
                                 'problem_id' => 'w1', 'prompt' => 'Work out 3/8 + 1/4.',
                                 'verified' => true }]
    }
  end
  let(:readiness_turn) do
    { 'concept_id' => 'top', 'hints_used' => 0, 'problem_expression' => '1/2 + 1/4',
      'prompt_markdown' => 'Work out 1/2 + 1/4.', 'status' => 'pending',
      'substage' => 'readiness_check', 'turn_kind' => 'readiness_check' }
  end

  def session_with(turn, misses: 0, node_queue: [], step_queue: [])
    { 'current_node' => { 'concept_id' => 'top', 'readiness_misses' => misses },
      'current_turn' => turn, 'node_index' => 1, 'node_queue' => node_queue, 'node_total' => 1,
      'phase' => 'gap_filling', 'step_number' => 4, 'step_queue' => step_queue }
  end

  def stub_items(session)
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(session),
                                                            get_resp.new(concept_map))
  end

  def stub_llm(data)
    allow(llm_provider).to receive(:complete_json).and_return(
      LLM::Response.new(data:, model: 'gemini', provider: 'gemini', text: '{}', usage: {})
    )
  end

  def eval_data(rating)
    { 'handout_discrepancy_credited' => false, 'misconception_type' => 'none',
      'rubric_rating' => rating, 'tutor_feedback' => 'Good effort.' }
  end

  def mastery_state_written?(state)
    have_received(:update_item).with(
      hash_including(expression_attribute_values: hash_including(':st' => state),
                     key: { 'PK' => 'MODULE#m1', 'SK' => 'MASTERY#top' })
    )
  end

  it 'starts with the foundational weak node on its terminology card' do
    stub_items(nil)
    allow(dynamodb_client).to receive(:query).and_return(
      query_resp.new([{ 'concept_id' => 'top', 'state' => 'gap' },
                      { 'concept_id' => 'base', 'state' => 'practising' }])
    )
    stub_llm('content_markdown' => 'Key terms...')

    session = service.current_or_start!(mod: maths_mod, account_id: 'g1')

    expect([session.dig('current_turn', 'concept_id'), session.dig('current_turn', 'substage'),
            session['node_queue'], session['node_total']]).to eq(
              ['base', 'terminology', ['top'], 2]
            )
  end

  it 'moves past a teach card to a worksheet practice problem without the model' do
    teach = readiness_turn.merge('substage' => 'worked_example', 'turn_kind' => 'teach')
    practice_step = { 'concept_id' => 'top', 'problem_id' => 'w1', 'substage' => 'practice',
                      'turn_kind' => 'practice' }
    stub_items(session_with(teach, step_queue: [practice_step]))
    allow(llm_provider).to receive(:complete_json)

    result = service.acknowledge!(mod: maths_mod, account_id: 'g1')

    expect(result[:session].dig('current_turn', 'prompt_markdown')).to eq('Work out 3/8 + 1/4.')
  end

  it 'marks a maths node ready on an exact, simplified readiness answer' do
    stub_items(session_with(readiness_turn))
    stub_llm(eval_data(1.0))

    service.submit_answer!(mod: maths_mod, account_id: 'g1', student_answer: '3/4')

    expect(dynamodb_client).to mastery_state_written?('ready')
  end

  it 'queues a fresh worked example after a first unsimplified maths miss' do
    stub_items(session_with(readiness_turn))
    stub_llm(eval_data(1.0))

    result = service.submit_answer!(mod: maths_mod, account_id: 'g1', student_answer: '6/8')

    expect([result[:evaluation]['readiness_result'],
            result[:session]['step_queue'].first['substage']]).to eq(%w[retry worked_example])
  end

  it 'leaves the node practising and moves on after a second miss' do
    stub_items(session_with(readiness_turn, misses: 1))
    stub_llm(eval_data(0.0))

    result = service.submit_answer!(mod: maths_mod, account_id: 'g1', student_answer: '2/6')

    expect([result[:evaluation]['readiness_result'], result[:session]['step_queue']]).to eq(
      ['moving_on', []]
    )
  end

  it 'passes a humanities readiness check at 0.5' do
    history_turn = readiness_turn.merge('problem_expression' => nil)
    stub_items(session_with(history_turn))
    stub_llm(eval_data(0.5))

    result = service.submit_answer!(mod: maths_mod.merge('domain' => 'humanities'),
                                    account_id: 'g1', student_answer: 'Trade grew.')

    expect(result[:evaluation]['readiness_result']).to eq('passed')
  end

  it 'moves the module to capstone once every queued node is done' do
    evaluated = readiness_turn.merge('status' => 'evaluated')
    stub_items(session_with(evaluated))

    service.continue!(mod: maths_mod, account_id: 'g1')

    expect(dynamodb_client).to have_received(:update_item).with(
      hash_including(expression_attribute_values: hash_including(':stage' => 'capstone'))
    )
  end

  it 'adds a hint to a pending practice turn' do
    practice = readiness_turn.merge('hints' => [], 'substage' => 'practice',
                                    'turn_kind' => 'practice')
    stub_items(session_with(practice))
    stub_llm('hint_markdown' => 'What do the denominators need to be?')

    result = service.hint!(mod: maths_mod, account_id: 'g1')

    expect([result[:hint]['level'], result[:hints_remaining]]).to eq([1, 1])
  end

  it 'refuses an answer when a teach card is showing' do
    stub_items(session_with(readiness_turn.merge('turn_kind' => 'teach')))

    expect { service.submit_answer!(mod: maths_mod, account_id: 'g1', student_answer: '1') }
      .to raise_error(Study::ConflictError)
  end
end
