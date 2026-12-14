# frozen_string_literal: true

module Study
  # The per-substage, per-subject task text that `GapFillingPrompts` sends to the
  # model.
  module GapFillingInstructions
    COMMAND_TERMS = 'Describe, Explain, Infer and Evaluate'

    class << self
      def teach(domain:, step:, node:, concept_map:)
        text = if step['substage'] == 'terminology'
                 terminology(domain, node)
               else
                 worked_example(domain, node, concept_map)
               end
        step['retry'] ? "#{text} The student just missed a check, so use a new angle." : text
      end

      def question(domain:, step:, node:, concept_map:)
        return readiness(domain) if step['substage'] == 'readiness_check'
        return humanities_practice(node) unless domain == 'maths'

        maths_practice(step, concept_map, node)
      end

      def hint(level)
        if level == 1
          return 'Give ONE short Socratic question that nudges toward the next step. ' \
                 'Do not reveal the answer.'
        end

        'Show a complete, step-by-step model solution that ends with the final answer.'
      end

      private def terminology(domain, node)
        if domain == 'maths'
          'List the key mathematical terms for this procedure, each with a one-line meaning, ' \
            'then summarise the rule in two or three sentences.'
        elsif node['kind'] == 'skill'
          "Teach the command terms #{COMMAND_TERMS}: what each asks for, and how they differ " \
            'when applied to this skill.'
        else
          'List the key vocabulary, names and dates for this concept, each with a one-line ' \
            'meaning.'
        end
      end

      private def worked_example(domain, node, concept_map)
        return maths_worked_example(concept_map, node) if domain == 'maths'

        if node['kind'] == 'skill'
          return 'Model a short answer for this skill step by step, showing how a bare ' \
                 'assertion becomes an explanation backed by evidence.'
        end

        'Explain this concept a different way: an everyday analogy, then its cause-and-effect ' \
          "links to: #{related_titles(concept_map, node)}."
      end

      private def maths_worked_example(concept_map, node)
        avoid = worksheet_prompts(concept_map, node)
        'Explain in plain words why the rule works, then walk through one example step by ' \
          "step. Use numbers that differ from these worksheet problems: #{avoid}. " \
          "Put the example's arithmetic in example_expression, such as '2/3 + 1/6'."
      end

      private def humanities_practice(node)
        if node['kind'] == 'skill'
          return 'Write one practice exercise for this skill, such as evaluating a source\'s ' \
                 'limitations or upgrading a bare assertion into an evidence-backed explanation. ' \
                 'Add a short source_excerpt when the exercise needs one.'
        end

        'Write one practice question asking the student to explain this concept in their own ' \
          'words with an example.'
      end

      private def maths_practice(step, concept_map, node)
        style = if step['scaffolded']
                  'Break it into numbered steps for the student to work through; they type only ' \
                    'the final answer.'
                else
                  'Pitch it at worksheet difficulty with no scaffolding.'
                end
        'Write one problem like these worksheet problems but with different numbers: ' \
          "#{worksheet_prompts(concept_map, node)}. #{style} " \
          'Set problem_expression to the arithmetic whose value is the final answer.'
      end

      private def readiness(domain)
        base = 'Write one unassisted check question at target difficulty. Include no hints, ' \
               'steps or answer.'
        domain == 'maths' ? "#{base} Set problem_expression to its arithmetic." : base
      end

      private def worksheet_prompts(concept_map, node)
        prompts = Array(concept_map['worksheet_problems'])
                  .select { |p| p['concept_id'].to_s == node['concept_id'].to_s }
                  .map { |p| p['prompt'] }
        prompts.empty? ? 'none uploaded' : prompts.join('; ')
      end

      private def related_titles(concept_map, node)
        ids = linked_ids(concept_map, node['concept_id'].to_s)
        titles = Array(concept_map['nodes']).select { |n| ids.include?(n['concept_id'].to_s) }
        titles.empty? ? 'the wider topic' : titles.map { |n| n['title'] }.join(', ')
      end

      private def linked_ids(concept_map, cid)
        Array(concept_map['edges']).flat_map do |edge|
          ends = [edge['from'].to_s, edge['to'].to_s]
          ends.include?(cid) ? ends - [cid] : []
        end
      end
    end
  end
end
