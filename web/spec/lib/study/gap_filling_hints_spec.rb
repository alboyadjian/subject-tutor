# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/study/gap_filling_hints'

RSpec.describe Study::GapFillingHints do
  let(:provider) { instance_double(LLM::GeminiAdapter) }
  let(:hints) { described_class.new(provider:) }
  let(:node) { { 'concept_id' => 'add', 'kind' => 'procedure', 'title' => 'Adding Fractions' } }
  let(:turn) do
    { 'hints' => [], 'hints_used' => 0, 'problem_expression' => '1/4 + 1/2',
      'prompt_markdown' => 'Work out 1/4 + 1/2.', 'status' => 'pending',
      'turn_kind' => 'practice' }
  end
  let(:prompts_sent) { [] }

  before do
    allow(provider).to receive(:complete_json) do |**args|
      prompts_sent << args[:messages].first[:content]
      LLM::Response.new(data: { 'hint_markdown' => "hint #{prompts_sent.size}" },
                        model: 'gemini', provider: 'gemini', text: '{}', usage: {})
    end
  end

  it 'gives a Socratic nudge first and the model solution second' do
    first = hints.next_hint(turn:, node:, domain: 'maths')
    second = hints.next_hint(turn: first, node:, domain: 'maths')

    expect([second['hints_used'], prompts_sent.first.include?('Socratic'),
            prompts_sent.last.include?('model solution')]).to eq([2, true, true])
  end

  it 'passes the Ruby-checked answer so the model solution ends correctly' do
    hints.next_hint(turn:, node:, domain: 'maths')

    expect(prompts_sent.first).to include('checked in Ruby): 3/4')
  end

  it 'refuses a third hint' do
    used_up = turn.merge('hints_used' => 2)

    expect { hints.next_hint(turn: used_up, node:, domain: 'maths') }
      .to raise_error(Study::ConflictError, /No hints left/)
  end

  it 'refuses hints on a readiness check' do
    readiness = turn.merge('turn_kind' => 'readiness_check')

    expect { hints.next_hint(turn: readiness, node:, domain: 'maths') }
      .to raise_error(Study::ConflictError)
  end
end
