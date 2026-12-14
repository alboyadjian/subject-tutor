# frozen_string_literal: true

require_relative 'tokenizer'

module Maths
  class Parser
    def self.parse(expression)
      new(expression).parse
    end

    def initialize(expression)
      @tokenizer = Tokenizer.new(expression)
    end

    def parse
      @tokens = @tokenizer.tokenize
      @pos = 0
      value = parse_expr
      raise ParseError, "Unexpected token #{@tokens[@pos].inspect}" if @pos < @tokens.size

      literal = single_literal?
      {
        form: literal ? @tokenizer.last_form : :expression,
        rational: value,
        simplified: literal && !@tokenizer.unsimplified
      }
    end

    private def single_literal?
      return true if @tokens.size == 1 && @tokens[0].is_a?(Rational)

      @tokens.size == 2 && @tokens[0] == '-' && @tokens[1].is_a?(Rational)
    end

    private def parse_expr
      left = parse_term
      while %w[+ -].include?(@tokens[@pos])
        operator = advance_token
        right = parse_term
        left = operator == '+' ? left + right : left - right
      end
      left
    end

    private def parse_term
      left = parse_factor
      while %w[* /].include?(@tokens[@pos])
        operator = advance_token
        right = parse_factor
        left = apply_mul_div(operator, left, right)
      end
      left
    end

    private def advance_token
      tok = @tokens[@pos]
      @pos += 1
      tok
    end

    private def apply_mul_div(operator, left, right)
      return left * right if operator == '*'
      raise ParseError, 'Division by zero' if right.zero?

      left / right
    end

    private def parse_factor
      return parse_unary if @tokens[@pos] == '-'
      return parse_parens if @tokens[@pos] == '('

      token = @tokens[@pos]
      raise ParseError, 'Expected number or expression' unless token.is_a?(Rational)

      @pos += 1
      token
    end

    private def parse_unary
      @pos += 1
      -parse_factor
    end

    private def parse_parens
      @pos += 1
      value = parse_expr
      raise ParseError, 'Missing closing parenthesis' unless @tokens[@pos] == ')'

      @pos += 1
      value
    end
  end
end
