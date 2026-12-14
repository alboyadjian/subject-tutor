# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/study/diagnostic_planner'

RSpec.describe Study::DiagnosticPlanner do
  let(:humanities_map) do
    {
      'edges' => [{ 'from' => 'c1', 'relation' => 'prerequisite', 'to' => 'c2' }],
      'nodes' => [
        { 'concept_id' => 'c1', 'kind' => 'concept', 'tier' => 'core', 'title' => 'Trade' },
        { 'concept_id' => 'c2', 'kind' => 'skill', 'tier' => 'core', 'title' => 'Source Analysis' },
        { 'concept_id' => 'c3', 'kind' => 'concept', 'tier' => 'enrichment', 'title' => 'Extra' }
      ]
    }
  end

  let(:maths_map) do
    {
      'edges' => [{ 'from' => 'm1', 'relation' => 'prerequisite', 'to' => 'm2' }],
      'nodes' => [
        { 'concept_id' => 'm1', 'kind' => 'procedure', 'tier' => 'core',
          'title' => 'Equivalent Fractions' },
        { 'concept_id' => 'm2', 'kind' => 'procedure', 'tier' => 'core',
          'title' => 'Adding Unlike Fractions' }
      ]
    }
  end

  it 'builds humanities queue with open_recall and at least one source_analysis turn' do
    queue = described_class.initial_queue(concept_map: humanities_map, domain: 'humanities')

    expect(queue.map { |s| s['turn_kind'] }).to eq(%w[open_recall targeted_concept source_analysis])
  end

  it 'builds maths queue starting with conceptual_why followed by target-first ladder' do
    queue = described_class.initial_queue(concept_map: maths_map, domain: 'maths')

    expect(queue.map { |s| [s['turn_kind'], s['concept_id']] }).to eq(
      [%w[conceptual_why m1], %w[maths_problem m2], %w[maths_problem m1]]
    )
  end

  it 'steps down to unvisited prerequisite nodes on wrong answers or not_sure' do
    queue = [{ 'concept_id' => 'm3', 'turn_kind' => 'maths_problem' },
             { 'concept_id' => 'm1', 'turn_kind' => 'maths_problem' }]
    adapted = described_class.adapt_queue(
      queue:, concept_map: maths_map,
      evaluation_context: { current_step: { 'concept_id' => 'm2' }, domain: 'maths',
                            not_sure: true, rubric_rating: 0.0, visited_concept_ids: ['m2'] }
    )

    expect(adapted.map { |s| s['concept_id'] }).to eq(%w[m1 m3])
  end
end
