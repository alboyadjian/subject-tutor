# frozen_string_literal: true

module Study
  # Derives per-node Mastery states and module-level baseline scores from
  # Diagnostic outcomes.
  module DiagnosticScorer
    class << self
      # Maps a `0.0..1.0` rubric rating to a Mastery state.
      #
      # Examples:
      #   DiagnosticScorer.mastery_state_for(1.0) # => 'secure'
      #   DiagnosticScorer.mastery_state_for(0.5) # => 'ready'
      #   DiagnosticScorer.mastery_state_for(0.0) # => 'gap'
      def mastery_state_for(rating)
        val = rating.to_f
        return 'secure' if val >= 0.9
        return 'ready' if val >= 0.4

        'gap'
      end

      # Computes weighted `core` node coverage (`0..100`) and selects
      # `next_stage` (`'capstone'` when every core node is `'secure'`, otherwise
      # `'gap_filling'`). Populates `content_score` and `skill_score` only for
      # `'humanities'`.
      def finalize(concept_map:, masteries:, domain:)
        core_nodes = Array(concept_map['nodes']).reject { |n| n['tier'] == 'enrichment' }
        by_id = Array(masteries).to_h { |m| [m['concept_id'].to_s, m] }
        diagnostic_score = weighted_percentage(core_nodes, by_id)
        subscores = humanities_subscores(core_nodes, by_id, domain)
        next_stage = all_secure?(core_nodes, by_id) ? 'capstone' : 'gap_filling'
        subscores.merge(diagnostic_score:, next_stage:)
      end

      def weighted_percentage(nodes, by_id)
        return 0 if nodes.empty?

        total = nodes.sum { |n| by_id.dig(n['concept_id'].to_s, 'latest_rating').to_f }
        ((total / nodes.size) * 100).round
      end

      def humanities_subscores(nodes, by_id, domain)
        return { content_score: nil, skill_score: nil } unless domain == 'humanities'

        skills, content = nodes.partition { |n| n['kind'] == 'skill' }
        {
          content_score: content.empty? ? nil : weighted_percentage(content, by_id),
          skill_score: skills.empty? ? nil : weighted_percentage(skills, by_id)
        }
      end

      def all_secure?(nodes, by_id)
        !nodes.empty? && nodes.all? { |n| by_id.dig(n['concept_id'].to_s, 'state') == 'secure' }
      end
    end
  end
end
