# frozen_string_literal: true

require_relative '../maths/verifier'

module Ingestion
  class ConceptMapSynthesizer
    SCHEMA = {
      'properties' => {
        'edges' => { 'type' => 'array' },
        'material_roles' => { 'type' => 'array' },
        'nodes' => { 'type' => 'array' },
        'source_notes' => { 'type' => 'array' },
        'worksheet_problems' => { 'type' => 'array' }
      },
      'required' => %w[nodes edges source_notes worksheet_problems],
      'type' => 'object'
    }.freeze

    def initialize(llm_provider:)
      @llm_provider = llm_provider
    end

    def synthesize!(domain:, materials_summary:, title:)
      response = @llm_provider.complete_json(
        system: system_prompt(domain),
        messages: [{ role: 'user', content: "Module: #{title}\n\n#{materials_summary}" }],
        schema: SCHEMA
      )
      problems = Array(response.data['worksheet_problems']).map { |prob| verify_problem(prob) }
      response.data.merge('worksheet_problems' => problems)
    end

    private def system_prompt(domain)
      "You synthesize a Year 7 #{domain} Concept map from normalized class Materials. " \
        'Classify each material role (study_guide, slide_deck, worksheet, notes), extract ' \
        'nodes (concept_id, title, summary, kind, tier core|enrichment, source_notes, ' \
        'reference_answer, grading_rubric), edges (from, to, relation prerequisite|causal), ' \
        'contradictions in source_notes, and worksheet_problems (problem_id, concept_id, ' \
        'prompt, expression).'
    end

    private def verify_problem(prob)
      expr = prob['expression'].to_s.strip
      return prob if expr.empty?

      eval_res = Maths::Verifier.evaluate(expr)
      prob.merge('canonical_answer' => eval_res[:canonical],
                 'mixed_answer' => eval_res[:mixed], 'verified' => true)
    rescue Maths::ParseError
      prob.merge('verified' => false)
    end
  end
end
