# frozen_string_literal: true

require_relative '../../models/attempt'
require_relative '../../models/mastery'
require_relative '../../models/study_session'
require_relative 'gap_filling_planner'

module Study
  # Records a graded Gap-filling turn: the `ATTEMPT#` item, the Mastery update,
  # and the readiness-check rules.
  #
  # A readiness check passes at `1.0` in maths (an exact, simplified answer) and
  # at `0.5` or better in humanities. A miss queues a fresh worked example,
  # practice and check. A second miss leaves the node `practising` and moves on,
  # because Capstone re-queues it when the score is under 85%.
  class GapFillingOutcome
    READINESS_THRESHOLDS = { 'maths' => 1.0 }.freeze
    DEFAULT_THRESHOLD = 0.5
    MAX_READINESS_MISSES = 2
    READINESS_NOTES = {
      'moving_on' => "We'll come back to this topic later. Let's keep going.",
      'passed' => "You're ready on this topic!",
      'retry' => "Let's look at this another way before you try again."
    }.freeze

    def initialize(store:)
      @store = store
    end

    # Returns `{ evaluation:, session: }` with the turn marked `evaluated`.
    def record!(mod:, session:, eval_res:, submission:)
      turn = session['current_turn']
      updates, eval_res = apply_rules(mod, session, eval_res)
      append_attempt(mod['module_id'], session, eval_res, submission)
      evaluated = turn.merge('evaluation' => eval_res, 'status' => 'evaluated',
                             'student_answer' => submission[:answer].to_s,
                             'student_working' => submission[:working].to_s)
      saved = StudySession.new(store: @store).save!(
        mod['module_id'], session.merge(updates).merge('current_turn' => evaluated)
      )
      { evaluation: eval_res, session: saved }
    end

    private def apply_rules(mod, session, eval_res)
      rating = eval_res['rubric_rating'].to_f
      return [practice_update(mod, session, rating), eval_res] unless readiness?(session)

      updates, result = readiness_update(mod, session, rating)
      note = READINESS_NOTES.fetch(result)
      [updates, eval_res.merge('readiness_result' => result,
                               'tutor_feedback' => "#{eval_res['tutor_feedback']}\n\n#{note}")]
    end

    private def readiness?(session)
      session.dig('current_turn', 'turn_kind') == 'readiness_check'
    end

    private def practice_update(mod, session, rating)
      update_mastery(mod, session['current_node'], 'practising', rating)
      {}
    end

    private def readiness_update(mod, session, rating)
      node = session['current_node']
      threshold = READINESS_THRESHOLDS.fetch(mod['domain'], DEFAULT_THRESHOLD)
      return [pass(mod, node, rating), 'passed'] if rating >= threshold

      miss(mod, node, rating)
    end

    private def pass(mod, node, rating)
      update_mastery(mod, node, 'ready', rating)
      { 'step_queue' => [] }
    end

    private def miss(mod, node, rating)
      update_mastery(mod, node, 'practising', rating)
      misses = node['readiness_misses'].to_i + 1
      retrying = misses < MAX_READINESS_MISSES
      steps = retrying ? GapFillingPlanner.retry_steps_for(node:) : []
      [{ 'current_node' => node.merge('readiness_misses' => misses), 'step_queue' => steps },
       retrying ? 'retry' : 'moving_on']
    end

    private def update_mastery(mod, node, state, rating)
      Mastery.new(store: @store).update_concept!(mod['module_id'], node['concept_id'],
                                                 rubric_rating: rating, state:)
    end

    private def append_attempt(module_id, session, eval_res, submission)
      Attempt.new(store: @store).append!(
        module_id:, attrs: attempt_attrs(session['current_turn'], session['step_number'], eval_res,
                                         submission)
      )
    end

    private def attempt_attrs(turn, step_number, eval_res, submission)
      {
        concept_ids: [turn['concept_id']], hints_used: turn['hints_used'].to_i,
        maths_check_status: eval_res['maths_check_status'],
        misconception_type: eval_res['misconception_type'], not_sure: submission[:not_sure],
        phase: 'gap_filling', prompt_summary: turn['prompt_markdown'],
        rubric_rating: eval_res['rubric_rating'], step_number:,
        student_answer: submission[:answer], student_working: submission[:working],
        substage: turn['substage'], tutor_feedback: eval_res['tutor_feedback'],
        turn_kind: turn['turn_kind']
      }
    end
  end
end
