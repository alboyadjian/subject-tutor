# frozen_string_literal: true

module Maths
  class ParseError < StandardError; end

  class Tokenizer
    MIXED_PATTERN = %r{\A(\d+)\s+(\d+)/(\d+)}
    FRACTION_PATTERN = %r{\A(\d+)/(\d+)}
    DECIMAL_PATTERN = /\A(\d+\.\d+)/
    INT_PATTERN = /\A(\d+)/
    OPERATOR_MAP = { '×' => '*', 'x' => '*', '÷' => '/' }.freeze

    attr_reader :unsimplified

    def initialize(input)
      @raw = input.to_s.strip
      @unsimplified = false
    end

    def tokenize
      raise ParseError, 'Empty expression' if @raw.empty?

      tokens = []
      rest = @raw.dup
      until rest.empty?
        rest = rest.sub(/\A\s+/, '')
        break if rest.empty?

        token, rest = next_token(rest)
        tokens << token
      end
      tokens
    end

    private def next_token(rest)
      return match_literal(rest) if rest.match?(/\A\d/)
      return [rest[0], rest[1..]] if %w[( ) + - * /].include?(rest[0])
      return [OPERATOR_MAP[rest[0]], rest[1..]] if OPERATOR_MAP.key?(rest[0])

      raise ParseError, "Unexpected character '#{rest[0]}'"
    end

    private def match_literal(rest)
      matched = match_fraction_or_mixed(rest) || match_decimal_or_int(rest)
      return matched if matched

      raise ParseError, "Unexpected token near '#{rest[0, 10]}'"
    end

    private def match_fraction_or_mixed(rest)
      if (match = rest.match(MIXED_PATTERN))
        [build_mixed(match[1], match[2], match[3]), rest[match[0].length..]]
      elsif (match = rest.match(FRACTION_PATTERN))
        [build_fraction(match[1], match[2]), rest[match[0].length..]]
      end
    end

    private def match_decimal_or_int(rest)
      if (match = rest.match(DECIMAL_PATTERN))
        [Rational(match[1]), rest[match[0].length..]]
      elsif (match = rest.match(INT_PATTERN))
        [Rational(match[1].to_i, 1), rest[match[0].length..]]
      end
    end

    private def build_mixed(whole, num, den)
      num_i = num.to_i
      den_i = den.to_i
      raise ParseError, 'Zero denominator' if den_i.zero?

      @unsimplified = true if num_i.gcd(den_i) > 1 || num_i >= den_i
      Rational(whole.to_i, 1) + Rational(num_i, den_i)
    end

    private def build_fraction(num, den)
      num_i = num.to_i
      den_i = den.to_i
      raise ParseError, 'Zero denominator' if den_i.zero?

      @unsimplified = true if num_i.gcd(den_i) > 1
      Rational(num_i, den_i)
    end
  end
end
