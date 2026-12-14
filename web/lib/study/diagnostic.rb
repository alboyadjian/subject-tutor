# frozen_string_literal: true

require_relative '../llm/resolver'
require_relative '../../models/concept_map'
require_relative '../../models/learning_module'
require_relative '../../models/study_session'
require_relative 'bundle_loader'
require_relative 'diagnostic_evaluator'
require_relative 'diagnostic_persistence'
require_relative 'diagnostic_planner'
require_relative 'diagnostic_scorer'
require_relative 'diagnostic_turn_builder'
require_relative 'errors'

module Study
  # Orchestrates the adaptive Diagnostic loop and persists active Turn Card
  # state in `StudySession` (`TURN#active`) for mid-session resume.
  class Diagnostic
    class ConflictError < Study::ConflictError; end

    def initialize(store:, llm_provider: nil, transport: nil)
      @store = store
      @llm_provider = llm_provider
      @transport = transport
    end

    # Returns the active Diagnostic session or starts Turn 1 from `CONCEPT_MAP`.
    #
    # Hydrates fresh 15-minute presigned S3 GET URLs into `asset_urls` on each
    # read rather than persisting expiring URLs in DynamoDB. Raises
    # `ConflictError` if the map is missing or has no core nodes.
    def current_or_start!(mod:, account_id:)
      existing = StudySession.new(store: @store).find(mod['module_id'])
      return hydrate_urls(existing, account_id:) if existing && existing['phase'] == 'diagnostic'

      concept_map = fetch_map!(mod['module_id'])
      queue = DiagnosticPlanner.initial_queue(concept_map:, domain: mod['domain'])
      raise ConflictError, 'Concept map has no core concepts.' if queue.empty?

      start_first_turn!(mod:, account_id:, concept_map:, queue:)
    end

    # Grades the pending turn, appends an immutable `ATTEMPT#` record, updates
    # `MASTERY#`, and adapts the remaining queue. Raises `ConflictError` if no
    # pending turn is active.
    def submit_answer!(mod:, account_id:, student_answer:, student_working: '', not_sure: false)
      session = load_pending_session!(mod['module_id'])
      concept_map = fetch_map!(mod['module_id'])
      submission = { answer: student_answer, not_sure:, working: student_working }
      provider = not_sure ? nil : resolve_provider(account_id)
      eval_res = DiagnosticEvaluator.new(provider:).evaluate(
        mod:, turn: session['current_turn'], concept_map:, submission:
      )
      DiagnosticPersistence.new(store: @store).record_outcome!(
        mod:, session:, concept_map:, eval_res:, submission:
      )
    end

    # Advances an evaluated turn to the next queued step, or finalizes
    # `diagnostic_score`, transitions the module stage, and clears `TURN#active`
    # when the queue is empty. Raises `ConflictError` unless the active turn is
    # `'evaluated'`.
    def continue!(mod:, account_id:)
      session = StudySession.new(store: @store).find(mod['module_id'])
      raise ConflictError, 'No evaluated turn ready to continue.' unless ready_to_continue?(session)

      queue = Array(session['queue'])
      return finish_diagnostic!(mod) if queue.empty?

      advance_next_turn!(mod:, account_id:, session:, queue:)
    end

    private def start_first_turn!(mod:, account_id:, concept_map:, queue:)
      turn = turn_builder(account_id).build(mod:, step: queue.first, concept_map:)
      state = {
        'current_turn' => turn, 'estimated_total' => queue.size,
        'phase' => 'diagnostic', 'queue' => queue.drop(1),
        'step_number' => 1, 'visited_concept_ids' => []
      }
      saved = StudySession.new(store: @store).save!(mod['module_id'], state)
      hydrate_urls(saved, account_id:)
    end

    private def advance_next_turn!(mod:, account_id:, session:, queue:)
      concept_map = fetch_map!(mod['module_id'])
      turn = turn_builder(account_id).build(mod:, step: queue.first, concept_map:)
      state = session.merge(
        'current_turn' => turn, 'queue' => queue.drop(1),
        'step_number' => session['step_number'].to_i + 1
      )
      saved = StudySession.new(store: @store).save!(mod['module_id'], state)
      { finished: false, session: hydrate_urls(saved, account_id:) }
    end

    private def finish_diagnostic!(mod)
      concept_map = fetch_map!(mod['module_id'])
      masteries = DiagnosticPersistence.new(store: @store).mark_unassessed_gaps!(mod['module_id'])
      scores = DiagnosticScorer.finalize(concept_map:, masteries:, domain: mod['domain'])
      LearningModule.new(store: @store).record_diagnostic_complete!(mod['module_id'], **scores)
      StudySession.new(store: @store).clear!(mod['module_id'])
      { finished: true, next_stage: scores[:next_stage], scores: }
    end

    private def load_pending_session!(module_id)
      session = StudySession.new(store: @store).find(module_id)
      return session if session && session.dig('current_turn', 'status') == 'pending'

      raise ConflictError, 'No pending Diagnostic turn found.'
    end

    private def ready_to_continue?(session)
      return false unless session && session['phase'] == 'diagnostic'

      session.dig('current_turn', 'status') == 'evaluated'
    end

    private def fetch_map!(module_id)
      map = ConceptMap.new(store: @store).find(module_id)
      return map if map

      raise ConflictError, 'Concept map not found.'
    end

    private def hydrate_urls(session, account_id:)
      loader = BundleLoader.new(store: @store)
      keys = Array(session.dig('current_turn', 'asset_keys'))
      urls = keys.filter_map { |k| loader.presign_asset_url(k, account_id:) }
      session.merge('current_turn' => session['current_turn'].merge('asset_urls' => urls))
    end

    private def turn_builder(account_id)
      DiagnosticTurnBuilder.new(store: @store, provider: resolve_provider(account_id))
    end

    private def resolve_provider(account_id)
      @llm_provider || LLM::Resolver.for_student(
        account_id, operation: :study_turn, store: @store, transport: @transport
      )
    end
  end
end
