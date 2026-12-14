# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Attempt do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { instance_spy(Aws::S3::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:fixed_clock) { -> { Time.utc(2026, 12, 14, 15, 0, 0) } }
  let(:repo) { described_class.new(clock: fixed_clock, store:) }

  it 'appends an immutable ATTEMPT# record with attribute_not_exists guard' do
    record = repo.append!(
      module_id: 'mod_1',
      attrs: {
        concept_ids: ['c1'],
        maths_check_status: 'exact_simplified',
        phase: 'diagnostic',
        prompt_summary: 'Solve 2/3 + 1/6',
        rubric_rating: 1.0,
        step_number: 2,
        student_answer: '5/6',
        student_working: '4/6 + 1/6 = 5/6',
        tutor_feedback: 'Great work!',
        turn_kind: 'maths_problem'
      }
    )

    expect([record['SK'].start_with?('ATTEMPT#2026-12-14T15:00:00.000Z#att_'),
            record['maths_check_status']]).to eq([true, 'exact_simplified'])
  end

  it 'writes using condition_expression attribute_not_exists(PK)' do
    repo.append!(module_id: 'mod_1', attrs: { phase: 'diagnostic', rubric_rating: 0.5 })

    expect(dynamodb_client).to have_received(:put_item).with(
      hash_including(condition_expression: 'attribute_not_exists(PK)')
    )
  end

  it 'lists attempts filtered by phase in chronological order' do
    query_resp = Struct.new(:items)
    allow(dynamodb_client).to receive(:query).and_return(
      query_resp.new([
                       { 'attempt_id' => 'a1', 'phase' => 'diagnostic' },
                       { 'attempt_id' => 'a2', 'phase' => 'gap_filling' }
                     ])
    )

    expect(repo.list('mod_1', phase: 'diagnostic').map { |a| a['attempt_id'] }).to eq(['a1'])
  end
end
