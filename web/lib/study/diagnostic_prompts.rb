# frozen_string_literal: true

module Study
  module DiagnosticPrompts
    QUESTION_SCHEMA = {
      'properties' => {
        'asset_keys' => { 'items' => { 'type' => 'string' }, 'type' => 'array' },
        'problem_expression' => { 'type' => 'string' },
        'prompt_markdown' => { 'type' => 'string' },
        'require_mixed' => { 'type' => 'boolean' },
        'source_excerpt' => { 'type' => 'string' }
      },
      'required' => %w[prompt_markdown],
      'type' => 'object'
    }.freeze

    MATHS_QUESTION_SCHEMA = QUESTION_SCHEMA.merge(
      'properties' => QUESTION_SCHEMA['properties'].except('source_excerpt')
    ).freeze

    EVAL_SCHEMA = {
      'properties' => {
        'demonstrated_concept_ids' => { 'items' => { 'type' => 'string' }, 'type' => 'array' },
        'handout_discrepancy_credited' => { 'type' => 'boolean' },
        'misconception_type' => { 'type' => 'string' },
        'rubric_rating' => { 'type' => 'number' },
        'tutor_feedback' => { 'type' => 'string' }
      },
      'required' => %w[
        handout_discrepancy_credited misconception_type rubric_rating tutor_feedback
      ],
      'type' => 'object'
    }.freeze

    class << self
      def question_schema(domain:, turn_kind:)
        domain == 'maths' || turn_kind == 'maths_problem' ? MATHS_QUESTION_SCHEMA : QUESTION_SCHEMA
      end

      def question_system(domain:, turn_kind:)
        "You are a warm, encouraging Year 7 #{domain} tutor running a Diagnostic step " \
          "(#{turn_kind}). Never include model answers or grading rubrics in the prompt. " \
          'Return JSON matching the schema.'
      end

      def question_user_prompt(domain:, step:, node:, concept_map:, bundle:)
        ["Turn kind: #{step['turn_kind']}",
         node ? "Target node: #{node['concept_id']} — #{node['title']} (#{node['summary']})" : nil,
         "Core node titles: #{core_titles(concept_map)}",
         turn_instructions(domain, step['turn_kind'], concept_map, node),
         bundle_context(bundle)].compact.join("\n\n")
      end

      def eval_system(domain:, phase_label: 'Diagnostic')
        "You evaluate a Year 7 #{domain} #{phase_label} answer. Be warm, concise, and " \
          'encouraging. Score rubric_rating as 0.0 (missing/inaccurate), 0.5 (partial), or ' \
          '1.0 (solid). Never penalize a student for repeating an error recorded in ' \
          'source_notes; credit handout recall (handout_discrepancy_credited: true) and ' \
          'gently note the correction.'
      end

      def eval_user_prompt(turn:, node:, concept_map:, submission:)
        [
          "Turn kind: #{turn['turn_kind']}",
          "Prompt: #{turn['prompt_markdown']}",
          reference_block(node),
          "Source notes: #{collect_source_notes(concept_map, node).join(' | ')}",
          submission[:maths_check] ? "Ruby check: #{submission[:maths_check].inspect}" : nil,
          submission[:working].to_s.empty? ? nil : "Student working: #{submission[:working]}",
          "Student answer: #{submission[:answer]}"
        ].compact.join("\n\n")
      end

      private def reference_block(node)
        return nil unless node

        "Reference answer: #{node['reference_answer']}\n" \
          "Rubric: #{node['grading_rubric']}"
      end

      private def core_titles(concept_map)
        Array(concept_map['nodes']).reject { |n| n['tier'] == 'enrichment' }
                                   .map { |n| "#{n['concept_id']}: #{n['title']}" }.join(', ')
      end

      private def turn_instructions(domain, turn_kind, concept_map, node)
        return source_analysis_hint if turn_kind == 'source_analysis'
        return maths_problem_hint(concept_map, node) if domain == 'maths' &&
                                                        turn_kind == 'maths_problem'
        return 'Ask a brief conceptual "why" question (1-2 sentences).' if
          turn_kind == 'conceptual_why'

        'Ask an open-ended recall question inviting the student to share what they remember.'
      end

      private def source_analysis_hint
        'Include a short source_excerpt and/or select relevant asset_keys. Ask a Year 7 ' \
          'source-analysis question testing Identify, Infer, Explain, or Evaluate limitations.'
      end

      private def maths_problem_hint(concept_map, node)
        examples = Array(concept_map['worksheet_problems'])
                   .select { |p| node && p['concept_id'].to_s == node['concept_id'].to_s }
                   .map { |p| p['prompt'] }.join('; ')
        'Create ONE isomorphic problem variant with DIFFERENT numbers (never copy verbatim: ' \
          "#{examples}). Present ONLY this single problem in prompt_markdown — do not include " \
          'a second problem or repeat the original worksheet problem. Set problem_expression ' \
          'to a valid arithmetic expression.'
      end

      private def bundle_context(bundle)
        excerpts = Array(bundle[:excerpts]).first(3).join("\n---\n")[0, 1800]
        assets = Array(bundle[:assets]).join(', ')
        "Material excerpts:\n#{excerpts}\nAvailable asset_keys: #{assets}"
      end
      private def collect_source_notes(concept_map, node)
        Array(concept_map['source_notes']) + Array(node&.dig('source_notes'))
      end
    end
  end
end
