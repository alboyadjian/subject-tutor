# frozen_string_literal: true

require_relative '../maths/verifier'
require_relative 'source_note_sanitizer'

module Ingestion
  class ConceptMapSynthesizer
    NODE_SCHEMA = {
      'properties' => {
        'concept_id' => { 'type' => 'string' },
        'grading_rubric' => { 'type' => 'string' },
        'kind' => { 'enum' => %w[concept skill procedure], 'type' => 'string' },
        'reference_answer' => { 'type' => 'string' },
        'source_notes' => { 'items' => { 'type' => 'string' }, 'type' => 'array' },
        'summary' => { 'type' => 'string' },
        'tier' => { 'enum' => %w[core enrichment], 'type' => 'string' },
        'title' => { 'type' => 'string' }
      },
      'required' => %w[concept_id title summary kind tier],
      'type' => 'object'
    }.freeze

    EDGE_SCHEMA = {
      'properties' => {
        'from' => { 'type' => 'string' },
        'relation' => { 'enum' => %w[prerequisite causal], 'type' => 'string' },
        'to' => { 'type' => 'string' }
      },
      'required' => %w[from to relation],
      'type' => 'object'
    }.freeze

    MATERIAL_ROLE_SCHEMA = {
      'properties' => {
        'material_id' => { 'type' => 'string' },
        'role' => { 'enum' => %w[study_guide slide_deck worksheet notes], 'type' => 'string' }
      },
      'required' => %w[material_id role],
      'type' => 'object'
    }.freeze

    PROBLEM_SCHEMA = {
      'properties' => {
        'concept_id' => { 'type' => 'string' },
        'expression' => { 'type' => 'string' },
        'problem_id' => { 'type' => 'string' },
        'prompt' => { 'type' => 'string' }
      },
      'required' => %w[problem_id concept_id prompt],
      'type' => 'object'
    }.freeze

    SCHEMA = {
      'properties' => {
        'edges' => { 'items' => EDGE_SCHEMA, 'type' => 'array' },
        'material_roles' => { 'items' => MATERIAL_ROLE_SCHEMA, 'type' => 'array' },
        'nodes' => { 'items' => NODE_SCHEMA, 'type' => 'array' },
        'source_notes' => { 'items' => { 'type' => 'string' }, 'type' => 'array' },
        'worksheet_problems' => { 'items' => PROBLEM_SCHEMA, 'type' => 'array' }
      },
      'required' => %w[nodes edges source_notes worksheet_problems],
      'type' => 'object'
    }.freeze

    def initialize(llm_provider:)
      @llm_provider = llm_provider
    end

    def synthesize!(domain:, materials_summary:, title:, material_filenames: {})
      response = @llm_provider.complete_json(
        system: system_prompt(domain),
        messages: [{ role: 'user', content: "Module: #{title}\n\n#{materials_summary}" }],
        schema: SCHEMA, max_tokens: 8192, thinking_level: :medium
      )
      problems = Array(response.data['worksheet_problems']).map { |prob| verify_problem(prob) }
      SourceNoteSanitizer.sanitize_map(
        response.data.merge('worksheet_problems' => problems), material_filenames
      )
    end

    private def system_prompt(domain)
      "You synthesize a Year 7 #{domain} Concept map from normalized class Materials. " \
        'Classify each material role (study_guide, slide_deck, worksheet, notes) using its ' \
        'material_id, extract nodes (concept_id, title, summary, kind, tier core|enrichment, ' \
        'source_notes, reference_answer, grading_rubric), edges (from, to, relation ' \
        'prerequisite|causal), and worksheet_problems (problem_id, concept_id, prompt, ' \
        'expression). Record clear factual errors, typos, or contradictions in source_notes ' \
        'in clear Year 7-friendly language: cite the human-readable filename (never raw ' \
        'material_id values like mat_...), state both what the material says and what the ' \
        'accurate fact is, and use the accurate fact in the canonical node summary and ' \
        'reference_answer.'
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
