# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/study/prompt_guard'

RSpec.describe Study::PromptGuard do
  let(:concept_map) do
    {
      'nodes' => [
        {
          'concept_id' => 'c1',
          'reference_answer' => 'The Grand Canal connected northern and southern grain routes.',
          'summary' => 'Trade and transport links',
          'title' => 'Grand Canal Trade'
        }
      ]
    }
  end

  it 'detects and strips leaked reference_answer strings from prompts' do
    leaked = 'Explain why the grand canal connected northern and southern grain routes.'
    sanitized = described_class.sanitize_prompt(
      leaked, concept_map:, fallback_node: concept_map['nodes'].first
    )

    expect([described_class.leaks_reference?(leaked, concept_map:),
            sanitized.include?('northern and southern grain routes')]).to eq([true, false])
  end

  it 'preserves safe prompts that do not leak reference answers' do
    safe = 'What do you remember about how the Grand Canal helped trade?'

    expect(described_class.sanitize_prompt(safe, concept_map:)).to eq(safe)
  end
end
