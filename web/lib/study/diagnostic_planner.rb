# frozen_string_literal: true

module Study
  # Builds and adapts the per-node Diagnostic turn queue.
  module DiagnosticPlanner
    class << self
      # Builds the initial turn queue from `core` nodes (`tier != 'enrichment'`):
      # - humanities: `open_recall`, then `targeted_concept` plus at least one
      #   `source_analysis` turn on a `skill` node
      # - maths: `conceptual_why` anchor, then `maths_problem` ordered deepest
      #   prerequisite-depth first so misses can step down
      def initial_queue(concept_map:, domain:)
        core = Array(concept_map['nodes']).reject { |n| n['tier'] == 'enrichment' }
        return [] if core.empty?

        domain == 'maths' ? build_maths_queue(core, concept_map) : build_humanities_queue(core)
      end

      # Moves unvisited `prerequisite` nodes to the front of `queue` when
      # `not_sure` is true or `rubric_rating < 0.4`.
      #
      # Examples:
      #   # Given edge m1 -> m2 (prerequisite) and miss on m2:
      #   adapt_queue(
      #     queue: [{ 'concept_id' => 'm3', 'turn_kind' => 'maths_problem' },
      #             { 'concept_id' => 'm1', 'turn_kind' => 'maths_problem' }],
      #     concept_map: map,
      #     evaluation_context: { current_step: { 'concept_id' => 'm2' },
      #                           domain: 'maths', not_sure: true,
      #                           visited_concept_ids: ['m2'] }
      #   )
      #   # => [{ 'concept_id' => 'm1', 'turn_kind' => 'maths_problem' },
      #   #     { 'concept_id' => 'm3', 'turn_kind' => 'maths_problem' }]
      def adapt_queue(queue:, concept_map:, evaluation_context:)
        return queue unless step_down_needed?(evaluation_context)

        prereqs = unvisited_prereqs(concept_map, evaluation_context)
        return queue if prereqs.empty?

        turn_kind = evaluation_context[:domain] == 'maths' ? 'maths_problem' : 'targeted_concept'
        prepended = prereqs.map { |cid| { 'concept_id' => cid, 'turn_kind' => turn_kind } }
        remaining = queue.reject { |item| prereqs.include?(item['concept_id'].to_s) }
        prepended + remaining
      end

      private def step_down_needed?(ctx)
        return false if ctx.dig(:current_step, 'concept_id').to_s.empty?

        ctx[:not_sure] || ctx[:rubric_rating].to_f < 0.4
      end

      private def unvisited_prereqs(concept_map, ctx)
        current_id = ctx.dig(:current_step, 'concept_id').to_s
        visited = Array(ctx[:visited_concept_ids]).map(&:to_s)
        prerequisite_ids(concept_map, current_id) - visited
      end

      def build_humanities_queue(core)
        skill_node = core.find { |n| n['kind'] == 'skill' } || core.first
        targeted = core.map do |node|
          is_skill = node['concept_id'] == skill_node['concept_id']
          kind = is_skill ? 'source_analysis' : 'targeted_concept'
          { 'concept_id' => node['concept_id'], 'turn_kind' => kind }
        end
        [{ 'concept_id' => nil, 'turn_kind' => 'open_recall' }] + targeted
      end

      def build_maths_queue(core, concept_map)
        ordered = order_by_depth_desc(core, concept_map)
        anchor = ordered.last || core.first
        steps = [{ 'concept_id' => anchor['concept_id'], 'turn_kind' => 'conceptual_why' }]
        ordered.each do |node|
          steps << { 'concept_id' => node['concept_id'], 'turn_kind' => 'maths_problem' }
        end
        steps
      end

      def order_by_depth_desc(nodes, concept_map)
        depths = nodes.to_h do |n|
          cid = n['concept_id'].to_s
          [cid, prereq_depth(cid, concept_map)]
        end
        nodes.sort_by { |n| -depths[n['concept_id'].to_s] }
      end

      def prereq_depth(concept_id, concept_map, seen = [])
        return 0 if seen.include?(concept_id)

        prereqs = prerequisite_ids(concept_map, concept_id)
        return 0 if prereqs.empty?

        1 + prereqs.map { |pid| prereq_depth(pid, concept_map, seen + [concept_id]) }.max
      end

      def prerequisite_ids(concept_map, concept_id)
        node_ids = Array(concept_map['nodes']).map { |n| n['concept_id'].to_s }
        Array(concept_map['edges']).filter_map do |edge|
          next unless edge['to'].to_s == concept_id && edge['relation'] == 'prerequisite'

          from_id = edge['from'].to_s
          from_id if node_ids.include?(from_id)
        end
      end
    end
  end
end
