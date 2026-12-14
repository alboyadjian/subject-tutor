# frozen_string_literal: true

require_relative '../../models/concept_map'
require_relative '../../models/mastery'
require_relative '../../models/study_session'
require_relative 'bundle_loader'
require_relative 'diagnostic_evaluator'
require_relative 'errors'
require_relative 'gap_filling_hints'
require_relative 'gap_filling_outcome'
require_relative 'gap_filling_planner'
require_relative 'gap_filling_progress'
require_relative 'gap_filling_turn_builder'
require_relative 'provider_resolution'

module Study
  # Runs the Gap-filling phase that follows the Diagnostic. Each weak `core` node
  # moves through terminology, a worked example, practice and a readiness check,
  # then the module moves to `capstone`.
  #
  # Shares `TURN#active` with `Study::Diagnostic`, told apart by
  # `phase: 'gap_filling'`. `GapFillingProgress` and `GapFillingOutcome` hold the
  # step and scoring rules.
  class GapFilling
    include ProviderResolution

    QUESTION_KINDS = %w[practice readiness_check].freeze

    def initialize(store:, llm_provider: nil, transport: nil)
      @store = store
      @llm_provider = llm_provider
      @transport = transport
    end

    # Returns the active session, or starts one from the weak nodes. Returns
    # `nil` when nothing needs coaching, after moving the module to `capstone`.
    #
    # Reads `gap_filling_targets` from the module, when present, instead of
    # selecting weak nodes from Mastery.
    def current_or_start!(mod:, account_id:)
      existing = sessions.find(mod['module_id'])
      return hydrate(existing, account_id) if existing && existing['phase'] == 'gap_filling'

      concept_map = fetch_map!(mod['module_id'])
      queue = weak_queue(mod, concept_map)
      if queue.empty?
        GapFillingProgress.new(store: @store, turn_builder: nil).finish!(mod)
        return nil
      end

      hydrate(progress(account_id).start!(mod:, concept_map:, node_queue: queue), account_id)
    end

    # Moves past a teach card. Raises `ConflictError` unless one is showing.
    def acknowledge!(mod:, account_id:)
      session = load_turn!(mod['module_id'], %w[teach], 'pending')
      advance!(mod, account_id, session)
    end

    # Grades the pending practice or readiness turn. Raises `ConflictError` if
    # there isn't one.
    def submit_answer!(mod:, account_id:, student_answer:, student_working: '', not_sure: false)
      session = load_turn!(mod['module_id'], QUESTION_KINDS, 'pending')
      submission = { answer: student_answer, not_sure:, working: student_working }
      eval_res = evaluator(account_id).evaluate(
        mod:, turn: session['current_turn'], concept_map: fetch_map!(mod['module_id']), submission:
      )
      GapFillingOutcome.new(store: @store).record!(mod:, session:, eval_res:, submission:)
    end

    # Adds the next hint to the pending practice turn and returns
    # `{ hint:, hints_remaining: }`.
    def hint!(mod:, account_id:)
      session = load_turn!(mod['module_id'], %w[practice], 'pending')
      turn = next_hint_turn(mod, account_id, session['current_turn'])
      sessions.save!(mod['module_id'], session.merge('current_turn' => turn))
      { hint: turn['hints'].last, hints_remaining: GapFillingHints::MAX_HINTS - turn['hints_used'] }
    end

    # Moves past a graded turn. Raises `ConflictError` unless one is showing.
    def continue!(mod:, account_id:)
      session = load_turn!(mod['module_id'], QUESTION_KINDS, 'evaluated')
      advance!(mod, account_id, session)
    end

    private def weak_queue(mod, concept_map)
      masteries = Mastery.new(store: @store).list(mod['module_id'])
      GapFillingPlanner.queue_for(concept_map:, masteries:,
                                  target_concept_ids: mod['gap_filling_targets'])
    end

    private def next_hint_turn(mod, account_id, turn)
      node = find_node(fetch_map!(mod['module_id']), turn['concept_id'])
      GapFillingHints.new(provider: resolve_provider(account_id))
                     .next_hint(turn:, node:, domain: mod['domain'])
    end

    private def advance!(mod, account_id, session)
      result = progress(account_id).advance!(mod:, concept_map: fetch_map!(mod['module_id']),
                                             session:)
      result[:session] ? result.merge(session: hydrate(result[:session], account_id)) : result
    end

    private def load_turn!(module_id, kinds, status)
      session = sessions.find(module_id)
      turn = session&.dig('current_turn') || {}
      if session&.dig('phase') == 'gap_filling' && kinds.include?(turn['turn_kind']) &&
         turn['status'] == status
        return session
      end

      raise ConflictError, 'That action does not match the current Gap-filling step.'
    end

    private def evaluator(account_id)
      DiagnosticEvaluator.new(provider: resolve_provider(account_id), phase_label: 'Gap-filling')
    end

    private def progress(account_id)
      builder = GapFillingTurnBuilder.new(store: @store, provider: resolve_provider(account_id))
      GapFillingProgress.new(store: @store, turn_builder: builder)
    end

    private def fetch_map!(module_id)
      map = ConceptMap.new(store: @store).find(module_id)
      return map if map

      raise ConflictError, 'Concept map not found.'
    end

    private def find_node(concept_map, concept_id)
      Array(concept_map['nodes']).find { |n| n['concept_id'].to_s == concept_id.to_s } || {}
    end

    private def hydrate(session, account_id)
      BundleLoader.new(store: @store).hydrate_turn_urls(session, account_id:)
    end

    private def sessions
      StudySession.new(store: @store)
    end
  end
end
