# frozen_string_literal: true

require_relative 'parser'

module Maths
  # Deterministic Year 7 arithmetic and fraction grader backed by Ruby `Rational`.
  # Used at ingestion for worksheet answer keys and during live maths turns so
  # arithmetic grading never depends on LLM guesses.
  module Verifier
    class << self
      # Parses and evaluates `expression` into exact `Rational` and formatted
      # representations. Raises `Maths::ParseError` on invalid syntax.
      #
      # Examples:
      #   Maths::Verifier.evaluate('2/3 + 1/6')
      #   # => { canonical: '5/6', decimal: 0.8333333333333334, form: :expression,
      #   #      mixed: nil, rational: (5/6), simplified: false }
      def evaluate(expression)
        parsed = Parser.parse(expression)
        rational = parsed[:rational]
        {
          canonical: format_canonical(rational),
          decimal: rational.to_f,
          form: parsed[:form],
          mixed: format_mixed(rational),
          rational:,
          simplified: parsed[:simplified]
        }
      end

      # Compares `student_input` against `expected_expression` and returns
      # `{ expected:, reason:, status:, student: }`.
      #
      # Statuses:
      # - `:exact_simplified` — equal value, reduced single literal (and mixed
      #   form when `require_mixed: true` and `expected[:mixed]` exists)
      # - `:equivalent_unsimplified` — equal value with `reason` set to
      #   `'not_lowest_terms'`, `'unevaluated_expression'`, or
      #   `'mixed_number_required'`
      # - `:incorrect` — unequal `Rational` value
      # - `:unparseable` — `student_input` failed `Parser.parse`
      def check_answer(student_input:, expected_expression:, require_mixed: false)
        expected = evaluate(expected_expression)
        student = evaluate(student_input)
        status, reason = classify_match(expected, student, require_mixed:)
        { expected:, reason:, status:, student: }
      rescue ParseError
        { expected: safe_evaluate(expected_expression), reason: nil,
          status: :unparseable, student: nil }
      end

      def format_canonical(rational)
        return rational.numerator.to_s if rational.denominator == 1

        "#{rational.numerator}/#{rational.denominator}"
      end

      # Formats an improper `Rational` as a mixed number, or returns `nil` for
      # integers and proper fractions.
      #
      # Examples:
      #   Maths::Verifier.format_mixed(Rational(7, 3)) # => '2 1/3'
      #   Maths::Verifier.format_mixed(Rational(2, 3)) # => nil
      def format_mixed(rational)
        return nil if rational.denominator == 1 || rational.abs < 1

        sign = rational.negative? ? '-' : ''
        abs_val = rational.abs
        whole = abs_val.numerator / abs_val.denominator
        rem = abs_val.numerator % abs_val.denominator
        "#{sign}#{whole} #{rem}/#{abs_val.denominator}"
      end

      private def classify_match(expected, student, require_mixed:)
        return [:incorrect, nil] unless student[:rational] == expected[:rational]
        return [:equivalent_unsimplified, unsimplified_reason(student)] unless student[:simplified]
        if require_mixed && expected[:mixed] && student[:form] != :mixed
          return [:equivalent_unsimplified, 'mixed_number_required']
        end

        [:exact_simplified, nil]
      end

      private def unsimplified_reason(student)
        student[:form] == :expression ? 'unevaluated_expression' : 'not_lowest_terms'
      end

      private def safe_evaluate(expr)
        evaluate(expr)
      rescue ParseError
        nil
      end
    end
  end
end
