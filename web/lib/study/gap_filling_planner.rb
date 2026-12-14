# frozen_string_literal: true

module Study
  # Orders weak Concept map nodes for Gap-filling and expands each node into the
  # steps of its four substages.
  module GapFillingPlanner
    WEAK_STATES = %w[gap practising].freeze
    ORDERING_RELATIONS = %w[prerequisite causal].freeze

    class << self
      # Returns the weak `core` concept ids, with each node after the nodes it
      # builds on through `prerequisite` or `causal` edges. Nodes caught in a cycle
      # keep their Concept map order.
      #
      # `target_concept_ids` replaces the Mastery-based selection when Capstone or
      # "Improve Mastery" queues specific nodes.
      #
      # Examples:
      #   # Edges a -> b (prerequisite); both weak; map order b, a:
      #   queue_for(concept_map: map, masteries: masteries) # => ['a', 'b']
      #   queue_for(concept_map: map, masteries: [], target_concept_ids: ['b']) # => ['b']
      def queue_for(concept_map:, masteries:, target_concept_ids: nil)
        weak = target_concept_ids ? Array(target_concept_ids).map(&:to_s) : weak_ids(masteries)
        topological_order(concept_map, core_ids(concept_map)).select { |cid| weak.include?(cid) }
      end

      # Returns the first pass of steps for one node:
      # - humanities: two teach cards, one practice exercise, one readiness check
      # - maths: two teach cards, a scaffolded variant, independent problems, and a
      #   readiness check, using the student's worksheet problems where they exist
      def steps_for(node:, domain:, concept_map:)
        cid = node['concept_id'].to_s
        practice = if domain == 'maths'
                     maths_steps(cid, concept_map)
                   else
                     [practice_step(cid), readiness_step(cid)]
                   end
        [teach_step(cid, 'terminology'), teach_step(cid, 'worked_example'), *practice]
      end

      # Returns the steps that follow a first missed readiness check: a fresh
      # worked example, one practice turn and a new readiness check.
      def retry_steps_for(node:)
        cid = node['concept_id'].to_s
        [teach_step(cid, 'worked_example').merge('retry' => true), practice_step(cid),
         readiness_step(cid)]
      end

      private def maths_steps(cid, concept_map)
        problems = worksheet_problems(concept_map, cid)
        practice_count = problems.size >= 3 ? 2 : [problems.size, 1].min
        independent = problems.first(practice_count).map { |p| practice_step(cid, p['problem_id']) }
        independent = [practice_step(cid)] if independent.empty?
        [practice_step(cid).merge('scaffolded' => true), *independent,
         readiness_step(cid, readiness_problem_id(problems, practice_count))]
      end

      # Holds back one worksheet problem for the readiness check once there are
      # enough for practice too.
      private def readiness_problem_id(problems, practice_count)
        problems.size >= 2 ? problems[practice_count]['problem_id'] : nil
      end

      private def worksheet_problems(concept_map, cid)
        Array(concept_map['worksheet_problems']).select do |prob|
          prob['concept_id'].to_s == cid && prob['verified'] == true &&
            !prob['expression'].to_s.strip.empty?
        end
      end

      private def teach_step(cid, substage)
        { 'concept_id' => cid, 'substage' => substage, 'turn_kind' => 'teach' }
      end

      private def practice_step(cid, problem_id = nil)
        step = { 'concept_id' => cid, 'substage' => 'practice', 'turn_kind' => 'practice' }
        problem_id ? step.merge('problem_id' => problem_id.to_s) : step
      end

      private def readiness_step(cid, problem_id = nil)
        step = { 'concept_id' => cid, 'substage' => 'readiness_check',
                 'turn_kind' => 'readiness_check' }
        problem_id ? step.merge('problem_id' => problem_id.to_s) : step
      end

      private def weak_ids(masteries)
        Array(masteries).select { |m| WEAK_STATES.include?(m['state']) }
                        .map { |m| m['concept_id'].to_s }
      end

      private def core_ids(concept_map)
        Array(concept_map['nodes']).reject { |n| n['tier'] == 'enrichment' }
                                   .map { |n| n['concept_id'].to_s }
      end

      private def topological_order(concept_map, ids)
        parents = parent_ids(concept_map, ids)
        remaining = ids.dup
        ordered = []
        until remaining.empty?
          nxt = remaining.find { |id| !parents[id].intersect?(remaining) } || remaining.first
          ordered << remaining.delete(nxt)
        end
        ordered
      end

      private def parent_ids(concept_map, ids)
        parents = ids.to_h { |id| [id, []] }
        Array(concept_map['edges']).each do |edge|
          next unless ORDERING_RELATIONS.include?(edge['relation'])

          to_id = edge['to'].to_s
          parents[to_id] << edge['from'].to_s if parents.key?(to_id)
        end
        parents
      end
    end
  end
end
