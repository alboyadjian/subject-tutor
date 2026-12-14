# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/maths/verifier'

RSpec.describe Maths::Verifier do
  describe '.evaluate' do
    it 'evaluates tight fractions, negatives, decimals, and mixed numbers with Rational' do
      results = [
        described_class.evaluate('2/3 + 1/6')[:canonical],
        described_class.evaluate('2 1/4 - 3/4')[:mixed],
        described_class.evaluate('3/5 x 10/9')[:canonical],
        described_class.evaluate('5/6 / 2/3')[:canonical],
        described_class.evaluate('-4/7')[:canonical],
        described_class.evaluate('.5 + 1/4')[:canonical]
      ]
      expect(results).to eq(['5/6', '1 1/2', '2/3', '5/4', '-4/7', '3/4'])
    end
  end

  describe '.check_answer' do
    it 'marks reduced answers including mixed numbers as :exact_simplified' do
      res = described_class.check_answer(student_input: '2/3', expected_expression: '3/5 x 10/9')
      mixed = described_class.check_answer(student_input: '2 1/3', expected_expression: '7/3')

      expect([res[:status], mixed[:status]]).to eq(%i[exact_simplified exact_simplified])
    end

    it 'distinguishes equivalent unsimplified fractions, 3/1, and unevaluated expressions' do
      unsim = described_class.check_answer(student_input: '6/10', expected_expression: '3/5')
      over_one = described_class.check_answer(student_input: '3/1', expected_expression: '3')
      expr = described_class.check_answer(student_input: '1/2 + 1/4', expected_expression: '3/4')

      expect([[unsim[:status], unsim[:reason]],
              [over_one[:status], over_one[:reason]],
              [expr[:status], expr[:reason]]]).to eq(
                [[:equivalent_unsimplified, 'not_lowest_terms'],
                 [:equivalent_unsimplified, 'not_lowest_terms'],
                 [:equivalent_unsimplified, 'unevaluated_expression']]
              )
    end

    it 'flags improper fraction when require_mixed is true' do
      res = described_class.check_answer(
        student_input: '7/3', expected_expression: '2 1/3', require_mixed: true
      )

      expect([res[:status], res[:reason]]).to eq(
        [:equivalent_unsimplified, 'mixed_number_required']
      )
    end

    it 'marks wrong values as :incorrect and invalid syntax as :unparseable' do
      wrong = described_class.check_answer(student_input: '2/5', expected_expression: '3/5')
      bad = described_class.check_answer(student_input: 'abc', expected_expression: '2/3')

      expect([wrong[:status], bad[:status]]).to eq(%i[incorrect unparseable])
    end
  end
end
