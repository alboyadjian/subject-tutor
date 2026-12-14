# frozen_string_literal: true

require_relative '../../models/learning_module'
require_relative '../../models/mastery'
require_relative '../../models/study_session'
require_relative 'gap_filling_planner'

module Study
  # Moves a Gap-filling session to its next step, its next node, or the end of
  # the phase.
  #
  # Session state lives in `TURN#active`:
  # - `current_node`: the node being coached, with its `readiness_misses`
  # - `step_queue`: the node's remaining steps
  # - `node_queue`: the nodes still to coach
  # - `node_index` and `node_total`: drive the "Topic N of M" breadcrumb
  class GapFillingProgress
    def initialize(store:, turn_builder:)
      @store = store
      @turn_builder = turn_builder
    end

    # Starts the first queued node and returns the saved session.
    def start!(mod:, concept_map:, node_queue:)
      state = { 'node_index' => 0, 'node_queue' => node_queue, 'node_total' => node_queue.size,
                'phase' => 'gap_filling', 'step_number' => 0 }
      begin_next_node(mod, concept_map, state)
    end

    # Returns `{ finished: false, session: }` after building the next turn. When
    # no steps or nodes remain, clears `TURN#active`, moves the module to
    # `capstone`, and returns `{ finished: true, session: nil }`.
    def advance!(mod:, concept_map:, session:)
      unless Array(session['step_queue']).empty?
        return { finished: false, session: next_step(mod, concept_map, session) }
      end
      unless Array(session['node_queue']).empty?
        return { finished: false, session: begin_next_node(mod, concept_map, session) }
      end

      finish!(mod)
      { finished: true, session: nil }
    end

    # Clears the session and unlocks Capstone.
    def finish!(mod)
      StudySession.new(store: @store).clear!(mod['module_id'])
      LearningModule.new(store: @store).update_stage!(mod['module_id'], 'capstone')
    end

    private def begin_next_node(mod, concept_map, state)
      concept_id, *rest = state['node_queue']
      node = Array(concept_map['nodes']).find { |n| n['concept_id'].to_s == concept_id }
      steps = GapFillingPlanner.steps_for(node:, domain: mod['domain'], concept_map:)
      next_step(mod, concept_map, state.merge(
                                    'current_node' => { 'concept_id' => concept_id,
                                                        'readiness_misses' => 0 },
                                    'node_index' => state['node_index'].to_i + 1,
                                    'node_queue' => rest, 'step_queue' => steps
                                  ))
    end

    private def next_step(mod, concept_map, state)
      step, *rest = state['step_queue']
      mark_substage(mod, state['current_node'], step)
      turn = @turn_builder.build(mod:, step:, concept_map:)
      StudySession.new(store: @store).save!(
        mod['module_id'], state.merge('current_turn' => turn, 'step_number' =>
          state['step_number'].to_i + 1, 'step_queue' => rest)
      )
    end

    private def mark_substage(mod, current_node, step)
      Mastery.new(store: @store).update_substage!(
        mod['module_id'], current_node['concept_id'],
        readiness_misses: current_node['readiness_misses'], state: 'practising',
        substage: step['substage']
      )
    end
  end
end
