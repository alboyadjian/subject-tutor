# frozen_string_literal: true

require_relative '../maths/verifier'
require_relative 'bundle_loader'
require_relative 'gap_filling_prompts'
require_relative 'prompt_guard'

module Study
  # Builds the Turn Card hash for one Gap-filling step: a teach card, a practice
  # question, or a readiness check.
  #
  # Maths turns carry a `problem_expression` that `DiagnosticEvaluator` grades
  # with `Maths::Verifier`. A model-written expression that won't parse is
  # dropped, so the turn falls back to rubric grading instead of a wrong key.
  class GapFillingTurnBuilder
    def initialize(store:, provider:)
      @store = store
      @provider = provider
    end

    # Returns a pending turn for `step`. Steps with a `problem_id` reuse the
    # student's own worksheet problem without calling the model.
    def build(mod:, step:, concept_map:)
      node = find_node(concept_map, step['concept_id'])
      base = base_turn(step, node)
      return base.merge(teach_fields(mod, step, node, concept_map)) if step['turn_kind'] == 'teach'

      problem = worksheet_problem(concept_map, step['problem_id'])
      fields = problem ? worksheet_fields(problem, concept_map, node) : nil
      base.merge(fields || question_fields(mod, step, node, concept_map))
    end

    private def base_turn(step, node)
      {
        'asset_keys' => [], 'concept_id' => step['concept_id'],
        'concept_kind' => node['kind'], 'concept_title' => node['title'], 'hints' => [],
        'hints_used' => 0, 'problem_id' => step['problem_id'], 'source_excerpt' => '',
        'status' => 'pending', 'substage' => step['substage'], 'turn_kind' => step['turn_kind']
      }.compact
    end

    private def teach_fields(mod, step, node, concept_map)
      content = GapFillingPrompts.teach_prompt(domain: mod['domain'], step:, node:, concept_map:)
      data = ask(mod, step, content, GapFillingPrompts::TEACH_SCHEMA)
      { 'prompt_markdown' => with_checked_answer(data['content_markdown'].to_s,
                                                 data['example_expression']) }
    end

    # Appends the Ruby-computed answer so a worked example never shows a wrong total.
    private def with_checked_answer(markdown, expression)
      canonical = canonical_for(expression)
      return markdown unless canonical

      "#{markdown}\n\n**Answer check:** `#{expression.strip}` = **#{canonical}**"
    end

    private def worksheet_fields(problem, concept_map, node)
      prompt = PromptGuard.sanitize_prompt(problem['prompt'].to_s, concept_map:,
                                                                   fallback_node: node)
      { 'problem_expression' => problem['expression'], 'prompt_markdown' => prompt,
        'require_mixed' => false }
    end

    private def question_fields(mod, step, node, concept_map)
      excerpts = mod['domain'] == 'maths' ? [] : bundle_excerpts(mod)
      content = GapFillingPrompts.question_prompt(domain: mod['domain'], step:, node:,
                                                  concept_map:, excerpts:)
      data = ask(mod, step, content, GapFillingPrompts.question_schema(domain: mod['domain']))
      question_hash(mod, step, data, concept_map, node)
    end

    private def question_hash(mod, step, data, concept_map, node)
      prompt = data['prompt_markdown'].to_s
      if step['substage'] == 'readiness_check'
        prompt = PromptGuard.sanitize_prompt(prompt, concept_map:, fallback_node: node)
      end
      expression = mod['domain'] == 'maths' && canonical_for(data['problem_expression'])
      { 'problem_expression' => expression ? data['problem_expression'].strip : nil,
        'prompt_markdown' => prompt, 'require_mixed' => data['require_mixed'] == true,
        'source_excerpt' => mod['domain'] == 'maths' ? '' : data['source_excerpt'].to_s }
    end

    private def ask(mod, step, content, schema)
      @provider.complete_json(
        system: GapFillingPrompts.system(domain: mod['domain'], substage: step['substage']),
        messages: [{ role: 'user', content: }], schema:
      ).data
    end

    private def canonical_for(expression)
      return nil if expression.to_s.strip.empty?

      Maths::Verifier.evaluate(expression.to_s)[:canonical]
    rescue Maths::ParseError
      nil
    end

    private def bundle_excerpts(mod)
      BundleLoader.new(store: @store).load_for_module(mod['module_id'])[:excerpts]
    end

    private def worksheet_problem(concept_map, problem_id)
      return nil if problem_id.to_s.empty?

      Array(concept_map['worksheet_problems']).find { |p| p['problem_id'].to_s == problem_id.to_s }
    end

    private def find_node(concept_map, concept_id)
      Array(concept_map['nodes']).find { |n| n['concept_id'].to_s == concept_id.to_s } || {}
    end
  end
end
