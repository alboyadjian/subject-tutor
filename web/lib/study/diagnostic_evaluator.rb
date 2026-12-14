# frozen_string_literal: true

require_relative '../maths/verifier'
require_relative 'diagnostic_prompts'

module Study
  # Grades a single Diagnostic or Gap-filling turn using deterministic Ruby
  # checks and LLM rubric evaluation.
  class DiagnosticEvaluator
    # `phase_label` names the phase in the grading prompt ("Diagnostic" or
    # "Gap-filling").
    def initialize(provider:, phase_label: 'Diagnostic')
      @provider = provider
      @phase_label = phase_label
    end

    # Evaluates `submission` (`{ answer:, working:, not_sure: }`) against `turn`:
    # - returns `rubric_rating: 0.0` immediately without calling an LLM when
    #   `not_sure` is true
    # - runs `Maths::Verifier.check_answer` first on turns with a
    #   `problem_expression` and clamps ratings (`1.0` exact, `0.5` unsimplified,
    #   `<= 0.5` otherwise)
    # - forces `rubric_rating` to `1.0` when `handout_discrepancy_credited` is
    #   true so handout errors never penalize the student
    def evaluate(mod:, turn:, concept_map:, submission:)
      return not_sure_evaluation if submission[:not_sure]

      maths_check = run_maths_check(turn, submission[:answer])
      node = find_node(concept_map, turn['concept_id'])
      data = call_eval_llm(
        domain: mod['domain'], turn:, node:, concept_map:,
        submission: submission.merge(maths_check:)
      )
      normalize_evaluation(data, maths_check)
    end

    private def call_eval_llm(domain:, turn:, node:, concept_map:, submission:)
      content = DiagnosticPrompts.eval_user_prompt(turn:, node:, concept_map:, submission:)
      @provider.complete_json(
        system: DiagnosticPrompts.eval_system(domain:, phase_label: @phase_label),
        messages: [{ role: 'user', content: }],
        schema: DiagnosticPrompts::EVAL_SCHEMA
      ).data
    end

    private def not_sure_evaluation
      {
        'demonstrated_concept_ids' => [], 'handout_discrepancy_credited' => false,
        'maths_check_status' => 'n/a', 'misconception_type' => 'not_sure',
        'rubric_rating' => 0.0,
        'tutor_feedback' => "No problem at all! That's exactly what the Diagnostic is for — " \
                            "we'll cover this together in Gap-filling."
      }
    end

    private def run_maths_check(turn, student_answer)
      return nil if turn['problem_expression'].to_s.strip.empty?

      Maths::Verifier.check_answer(
        student_input: student_answer,
        expected_expression: turn['problem_expression'],
        require_mixed: turn['require_mixed'] == true
      )
    end

    private def normalize_evaluation(data, maths_check)
      credited = data['handout_discrepancy_credited']
      rating = clamp_rating(data['rubric_rating'], credited, maths_check)
      status = maths_check ? maths_check[:status].to_s : 'n/a'
      data.merge(
        'maths_check_status' => status,
        'maths_reason' => maths_check&.dig(:reason),
        'rubric_rating' => rating
      )
    end

    private def clamp_rating(raw_rating, credited, maths_check)
      return 1.0 if credited == true
      return raw_rating.to_f.clamp(0.0, 1.0) unless maths_check

      case maths_check[:status]
      when :exact_simplified then 1.0
      when :equivalent_unsimplified then 0.5
      else [raw_rating.to_f, 0.5].min
      end
    end

    private def find_node(concept_map, concept_id)
      return nil if concept_id.nil?

      Array(concept_map['nodes']).find { |n| n['concept_id'].to_s == concept_id.to_s }
    end
  end
end
