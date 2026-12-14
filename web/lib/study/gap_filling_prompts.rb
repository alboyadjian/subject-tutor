# frozen_string_literal: true

require_relative 'gap_filling_instructions'

module Study
  # Prompt text and JSON schemas for Gap-filling teach cards, questions and hints.
  #
  # Teach cards and hints may draw on `reference_answer`, per the study-loop design.
  # Readiness-check prompts never receive it.
  module GapFillingPrompts
    TEACH_SCHEMA = {
      'properties' => {
        'content_markdown' => { 'type' => 'string' },
        'example_expression' => { 'type' => 'string' }
      },
      'required' => %w[content_markdown],
      'type' => 'object'
    }.freeze

    QUESTION_SCHEMA = {
      'properties' => {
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

    HINT_SCHEMA = {
      'properties' => { 'hint_markdown' => { 'type' => 'string' } },
      'required' => %w[hint_markdown],
      'type' => 'object'
    }.freeze

    class << self
      def question_schema(domain:)
        domain == 'maths' ? MATHS_QUESTION_SCHEMA : QUESTION_SCHEMA
      end

      def system(domain:, substage:)
        "You are a warm, encouraging Year 7 #{domain} tutor in the Gap-filling phase " \
          "(#{substage}). Use short sentences an 11-year-old can follow, and $...$ for maths. " \
          'Return JSON matching the schema.'
      end

      def teach_prompt(domain:, step:, node:, concept_map:)
        [node_block(node, include_reference: true),
         GapFillingInstructions.teach(domain:, step:, node:, concept_map:)].join("\n\n")
      end

      # Builds the question prompt. Readiness checks omit the reference answer
      # and rubric so the prompt can't hand the student the answer.
      def question_prompt(domain:, step:, node:, concept_map:, excerpts:)
        readiness = step['substage'] == 'readiness_check'
        [node_block(node, include_reference: !readiness),
         GapFillingInstructions.question(domain:, step:, node:, concept_map:),
         excerpt_block(excerpts)].compact.join("\n\n")
      end

      # Builds a hint prompt. Level 1 asks for one Socratic nudge; level 2 asks for
      # the full worked solution.
      def hint_prompt(turn:, node:, level:, verified_answer:)
        [node_block(node, include_reference: true),
         "Question: #{turn['prompt_markdown']}",
         verified_answer ? "Correct final answer (checked in Ruby): #{verified_answer}" : nil,
         GapFillingInstructions.hint(level)].compact.join("\n\n")
      end

      private def node_block(node, include_reference:)
        lines = ["Concept: #{node['title']} (#{node['kind']}) — #{node['summary']}"]
        if include_reference
          lines << "Reference answer: #{node['reference_answer']}"
          lines << "Rubric: #{node['grading_rubric']}"
        end
        lines.join("\n")
      end

      private def excerpt_block(excerpts)
        text = Array(excerpts).first(3).join("\n---\n")[0, 1800]
        text.empty? ? nil : "Material excerpts:\n#{text}"
      end
    end
  end
end
