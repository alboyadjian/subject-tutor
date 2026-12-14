# frozen_string_literal: true

require_relative '../maths/verifier'
require_relative 'errors'
require_relative 'gap_filling_prompts'

module Study
  # Produces "Give me a hint" replies for Gap-filling practice turns.
  #
  # The first hint is one Socratic nudge and the second is the full model
  # solution. Hints are logged on the turn but never change Mastery: only the
  # readiness check decides whether a node is ready.
  class GapFillingHints
    MAX_HINTS = 2

    def initialize(provider:)
      @provider = provider
    end

    # Returns `turn` with the next hint appended to `hints` and `hints_used`
    # incremented. Raises `Study::ConflictError` unless `turn` is a pending
    # practice turn with a hint left.
    def next_hint(turn:, node:, domain:)
      assert_hint_available!(turn)
      level = turn['hints_used'].to_i + 1
      markdown = request_hint(turn, node, domain, level)
      turn.merge('hints' => Array(turn['hints']) + [{ 'level' => level, 'markdown' => markdown }],
                 'hints_used' => level)
    end

    private def assert_hint_available!(turn)
      unless turn['turn_kind'] == 'practice' && turn['status'] == 'pending'
        raise ConflictError, 'Hints are only available on unanswered practice questions.'
      end
      return if turn['hints_used'].to_i < MAX_HINTS

      raise ConflictError, 'No hints left for this question.'
    end

    private def request_hint(turn, node, domain, level)
      content = GapFillingPrompts.hint_prompt(turn:, node:, level:,
                                              verified_answer: verified_answer(turn))
      @provider.complete_json(
        system: GapFillingPrompts.system(domain:, substage: 'hint'),
        messages: [{ role: 'user', content: }], schema: GapFillingPrompts::HINT_SCHEMA
      ).data['hint_markdown'].to_s
    end

    private def verified_answer(turn)
      return nil if turn['problem_expression'].to_s.empty?

      Maths::Verifier.evaluate(turn['problem_expression'])[:canonical]
    rescue Maths::ParseError
      nil
    end
  end
end
