# frozen_string_literal: true

require_relative '../maths/verifier'
require_relative 'bundle_loader'
require_relative 'diagnostic_prompts'
require_relative 'prompt_guard'

module Study
  class DiagnosticTurnBuilder
    def initialize(store:, provider:)
      @store = store
      @provider = provider
    end

    def build(mod:, step:, concept_map:)
      node = find_node(concept_map, step['concept_id'])
      bundle = BundleLoader.new(store: @store).load_for_module(mod['module_id'])
      data = generate_question_json(mod:, step:, node:, concept_map:, bundle:)
      prompt = PromptGuard.sanitize_prompt(
        data['prompt_markdown'], concept_map:, fallback_node: node
      )
      turn = assemble_turn_hash(step:, node:, data:, prompt:, bundle:)
      turn['source_excerpt'] = '' if maths_turn?(mod, step)
      turn
    end

    private def generate_question_json(mod:, step:, node:, concept_map:, bundle:)
      domain = mod['domain']
      turn_kind = step['turn_kind']
      system = DiagnosticPrompts.question_system(domain:, turn_kind:)
      content = DiagnosticPrompts.question_user_prompt(
        domain:, step:, node:, concept_map:, bundle:
      )
      schema = DiagnosticPrompts.question_schema(domain:, turn_kind:)
      @provider.complete_json(system:, messages: [{ role: 'user', content: }], schema:).data
    end

    private def assemble_turn_hash(step:, node:, data:, prompt:, bundle:)
      expr, require_mixed = verified_maths_expr(step, data)
      valid_assets = Array(data['asset_keys']).select { |k| bundle[:assets].include?(k) }
      {
        'asset_keys' => valid_assets, 'concept_id' => step['concept_id'],
        'concept_kind' => node&.dig('kind') || 'overview',
        'concept_title' => node&.dig('title') || 'Module Overview',
        'problem_expression' => expr, 'prompt_markdown' => prompt,
        'require_mixed' => require_mixed, 'source_excerpt' => data['source_excerpt'].to_s,
        'status' => 'pending', 'turn_kind' => step['turn_kind']
      }
    end

    private def verified_maths_expr(step, data)
      return [nil, false] unless step['turn_kind'] == 'maths_problem'

      expr = data['problem_expression'].to_s.strip
      Maths::Verifier.evaluate(expr)
      [expr, data['require_mixed'] == true]
    rescue Maths::ParseError
      ['1/2 + 1/4', false]
    end

    private def maths_turn?(mod, step)
      mod['domain'] == 'maths' || step['turn_kind'] == 'maths_problem'
    end

    private def find_node(concept_map, concept_id)
      return nil if concept_id.nil?

      Array(concept_map['nodes']).find { |n| n['concept_id'].to_s == concept_id.to_s }
    end
  end
end
