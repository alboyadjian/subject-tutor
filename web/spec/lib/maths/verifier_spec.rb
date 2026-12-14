# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/maths/verifier'

RSpec.describe Maths::Verifier do
  describe '.evaluate' do
    it 'evaluates tight fractions and mixed numbers with exact Rational precision' do
      expect([described_class.evaluate('2/3 + 1/6')[:canonical],
              described_class.evaluate('2 1/4 - 3/4')[:mixed],
              described_class.evaluate('3/5 x 10/9')[:canonical],
              described_class.evaluate('5/6 / 2/3')[:canonical]]).to eq(['5/6', '1 1/2', '2/3',
                                                                         '5/4'])
    end
  end

  describe '.check_answer' do
    it 'marks reduced answers as :exact_simplified' do
      res = described_class.check_answer(student_input: '2/3', expected_expression: '3/5 x 10/9')

      expect(res[:status]).to eq(:exact_simplified)
    end

    it 'distinguishes equivalent unsimplified fractions as :equivalent_unsimplified' do
      res = described_class.check_answer(student_input: '4/6', expected_expression: '2/3')

      expect(res[:status]).to eq(:equivalent_unsimplified)
    end

    it 'marks wrong values as :incorrect and invalid syntax as :unparseable' do
      wrong = described_class.check_answer(student_input: '1/2', expected_expression: '2/3')
      bad = described_class.check_answer(student_input: 'abc', expected_expression: '2/3')

      expect([wrong[:status], bad[:status]]).to eq(%i[incorrect unparseable])
    end
  end
end
