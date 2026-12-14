# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/study/gap_filling_planner'

RSpec.describe Study::GapFillingPlanner do
  let(:concept_map) do
    {
      'edges' => [{ 'from' => 'base', 'relation' => 'prerequisite', 'to' => 'mid' },
                  { 'from' => 'mid', 'relation' => 'causal', 'to' => 'top' }],
      'nodes' => [
        { 'concept_id' => 'top', 'tier' => 'core' },
        { 'concept_id' => 'mid', 'tier' => 'core' },
        { 'concept_id' => 'base', 'tier' => 'core' },
        { 'concept_id' => 'extra', 'tier' => 'enrichment' }
      ],
      'worksheet_problems' => problems
    }
  end
  let(:problems) { [] }
  let(:masteries) do
    [{ 'concept_id' => 'top', 'state' => 'gap' }, { 'concept_id' => 'mid', 'state' => 'secure' },
     { 'concept_id' => 'base', 'state' => 'practising' },
     { 'concept_id' => 'extra', 'state' => 'gap' }]
  end

  describe '.queue_for' do
    it 'orders weak core nodes after the nodes they build on' do
      expect(described_class.queue_for(concept_map:, masteries:)).to eq(%w[base top])
    end

    it 'keeps Concept map order for nodes caught in a cycle' do
      cyclic = concept_map.merge(
        'edges' => [{ 'from' => 'top', 'relation' => 'prerequisite', 'to' => 'base' },
                    { 'from' => 'base', 'relation' => 'prerequisite', 'to' => 'top' }]
      )

      expect(described_class.queue_for(concept_map: cyclic, masteries:)).to eq(%w[top base])
    end

    it 'uses target_concept_ids instead of Mastery when given' do
      queue = described_class.queue_for(concept_map:, masteries:, target_concept_ids: ['mid'])

      expect(queue).to eq(['mid'])
    end
  end

  describe '.steps_for' do
    it 'walks humanities nodes through all four substages' do
      steps = described_class.steps_for(node: { 'concept_id' => 'top' }, domain: 'humanities',
                                        concept_map:)

      expect(steps.map { |s| s['substage'] }).to eq(%w[terminology worked_example practice
                                                       readiness_check])
    end

    context 'with three verified worksheet problems on a maths node' do
      let(:problems) do
        %w[p1 p2 p3].map do |pid|
          { 'concept_id' => 'top', 'expression' => '1/2 + 1/4', 'problem_id' => pid,
            'verified' => true }
        end
      end

      it 'uses two for independent practice and one for the readiness check' do
        steps = described_class.steps_for(node: { 'concept_id' => 'top' }, domain: 'maths',
                                          concept_map:)

        expect(steps.map { |s| [s['substage'], s['problem_id'], s['scaffolded']] }).to eq(
          [['terminology', nil, nil], ['worked_example', nil, nil], ['practice', nil, true],
           ['practice', 'p1', nil], ['practice', 'p2', nil], ['readiness_check', 'p3', nil]]
        )
      end
    end

    it 'falls back to variants on a maths node without worksheet problems' do
      steps = described_class.steps_for(node: { 'concept_id' => 'top' }, domain: 'maths',
                                        concept_map:)

      expect(steps.drop(2).map { |s| [s['substage'], s.key?('problem_id')] }).to eq(
        [['practice', false], ['practice', false], ['readiness_check', false]]
      )
    end
  end

  describe '.retry_steps_for' do
    it 'restarts from a fresh worked example' do
      steps = described_class.retry_steps_for(node: { 'concept_id' => 'top' })

      expect(steps.map { |s| s['substage'] }).to eq(%w[worked_example practice readiness_check])
    end
  end
end
