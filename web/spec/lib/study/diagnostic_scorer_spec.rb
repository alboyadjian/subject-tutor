# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/study/diagnostic_scorer'

RSpec.describe Study::DiagnosticScorer do
  let(:concept_map) do
    {
      'nodes' => [
        { 'concept_id' => 'c1', 'kind' => 'concept', 'tier' => 'core' },
        { 'concept_id' => 'c2', 'kind' => 'skill', 'tier' => 'core' },
        { 'concept_id' => 'c3', 'kind' => 'concept', 'tier' => 'enrichment' }
      ]
    }
  end

  it 'computes weighted diagnostic_score and humanities content/skill sub-scores' do
    masteries = [
      { 'concept_id' => 'c1', 'latest_rating' => 1.0, 'state' => 'secure' },
      { 'concept_id' => 'c2', 'latest_rating' => 0.5, 'state' => 'ready' },
      { 'concept_id' => 'c3', 'latest_rating' => 0.0, 'state' => 'gap' }
    ]
    result = described_class.finalize(concept_map:, masteries:, domain: 'humanities')

    expect(result).to eq(content_score: 100, diagnostic_score: 75, next_stage: 'gap_filling',
                         skill_score: 50)
  end

  it 'routes directly to capstone when every core node is secure' do
    masteries = [
      { 'concept_id' => 'c1', 'latest_rating' => 1.0, 'state' => 'secure' },
      { 'concept_id' => 'c2', 'latest_rating' => 1.0, 'state' => 'secure' }
    ]
    result = described_class.finalize(concept_map:, masteries:, domain: 'maths')

    expect(result).to eq(content_score: nil, diagnostic_score: 100, next_stage: 'capstone',
                         skill_score: nil)
  end
end
