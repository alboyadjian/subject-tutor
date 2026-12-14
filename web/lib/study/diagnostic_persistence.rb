# frozen_string_literal: true

require_relative '../../models/attempt'
require_relative '../../models/mastery'
require_relative '../../models/study_session'
require_relative 'diagnostic_planner'
require_relative 'diagnostic_scorer'

module Study
  class DiagnosticPersistence
    def initialize(store:)
      @store = store
    end

    def record_outcome!(mod:, session:, concept_map:, eval_res:, submission:)
      record_attempt!(mod['module_id'], session, eval_res, submission)
      update_masteries!(mod['module_id'], session['current_turn'], eval_res)
      save_evaluated_session!(mod, session, concept_map, eval_res, submission)
    end

    def mark_unassessed_gaps!(module_id)
      repo = Mastery.new(store: @store)
      repo.list(module_id).map do |m|
        next m unless m['state'] == 'unassessed' && m['tier'] != 'enrichment'

        repo.update_concept!(module_id, m['concept_id'], state: 'gap', rubric_rating: 0.0)
        m.merge('latest_rating' => 0.0, 'state' => 'gap')
      end
    end

    private def record_attempt!(module_id, session, eval_res, submission)
      turn = session['current_turn']
      Attempt.new(store: @store).append!(
        module_id:, attrs: build_attempt_attrs(turn, session, eval_res, submission)
      )
    end

    private def build_attempt_attrs(turn, session, eval_res, submission)
      {
        concept_ids: [turn['concept_id']].compact,
        handout_discrepancy_credited: eval_res['handout_discrepancy_credited'],
        maths_check_status: eval_res['maths_check_status'],
        misconception_type: eval_res['misconception_type'], not_sure: submission[:not_sure],
        phase: 'diagnostic', prompt_summary: turn['prompt_markdown'],
        rubric_rating: eval_res['rubric_rating'], step_number: session['step_number'],
        student_answer: submission[:answer], student_working: submission[:working],
        tutor_feedback: eval_res['tutor_feedback'], turn_kind: turn['turn_kind']
      }
    end

    private def update_masteries!(module_id, turn, eval_res)
      repo = Mastery.new(store: @store)
      rating = eval_res['rubric_rating'].to_f
      state = DiagnosticScorer.mastery_state_for(rating)
      if turn['concept_id']
        repo.update_concept!(module_id, turn['concept_id'], state:, rubric_rating: rating)
      else
        Array(eval_res['demonstrated_concept_ids']).each do |cid|
          repo.update_concept!(module_id, cid, state: 'ready', rubric_rating: 0.5)
        end
      end
    end

    private def save_evaluated_session!(mod, session, concept_map, eval_res, submission)
      turn = session['current_turn']
      visited = (Array(session['visited_concept_ids']) + [turn['concept_id']].compact).uniq
      eval_ctx = { current_step: turn, domain: mod['domain'], not_sure: submission[:not_sure],
                   rubric_rating: eval_res['rubric_rating'], visited_concept_ids: visited }
      adapted = DiagnosticPlanner.adapt_queue(
        queue: Array(session['queue']), concept_map:, evaluation_context: eval_ctx
      )
      updated = evaluated_turn_payload(turn, eval_res, submission)
      { evaluation: eval_res,
        session: persist_session(mod['module_id'], session, updated, adapted, visited) }
    end

    private def evaluated_turn_payload(turn, eval_res, submission)
      turn.merge(
        'evaluation' => eval_res,
        'not_sure' => submission[:not_sure] == true,
        'status' => 'evaluated',
        'student_answer' => submission[:answer].to_s,
        'student_working' => submission[:working].to_s
      )
    end

    private def persist_session(module_id, session, updated_turn, queue, visited)
      StudySession.new(store: @store).save!(
        module_id,
        session.merge('current_turn' => updated_turn, 'queue' => queue,
                      'visited_concept_ids' => visited)
      )
    end
  end
end
