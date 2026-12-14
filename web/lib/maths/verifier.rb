# frozen_string_literal: true

require_relative 'parser'

module Maths
  module Verifier
    class << self
      def evaluate(expression)
        parsed = Parser.parse(expression)
        rational = parsed[:rational]
        {
          canonical: format_canonical(rational),
          decimal: rational.to_f,
          mixed: format_mixed(rational),
          rational:,
          simplified: parsed[:simplified]
        }
      end

      def check_answer(student_input:, expected_expression:)
        expected = evaluate(expected_expression)
        student = evaluate(student_input)
        status = classify_match(expected, student)
        { expected:, status:, student: }
      rescue ParseError
        { expected: safe_evaluate(expected_expression), status: :unparseable, student: nil }
      end

      def format_canonical(rational)
        return rational.numerator.to_s if rational.denominator == 1

        "#{rational.numerator}/#{rational.denominator}"
      end

      def format_mixed(rational)
        return nil if rational.denominator == 1 || rational.abs < 1

        sign = rational.negative? ? '-' : ''
        abs_val = rational.abs
        whole = abs_val.numerator / abs_val.denominator
        rem = abs_val.numerator % abs_val.denominator
        "#{sign}#{whole} #{rem}/#{abs_val.denominator}"
      end

      private def classify_match(expected, student)
        return :incorrect unless student[:rational] == expected[:rational]

        student[:simplified] ? :exact_simplified : :equivalent_unsimplified
      end

      private def safe_evaluate(expr)
        evaluate(expr)
      rescue ParseError
        nil
      end
    end
  end
end
