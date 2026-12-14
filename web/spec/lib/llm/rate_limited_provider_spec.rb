# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/llm'

RSpec.describe LLM::RateLimitedProvider do
  let(:usage_limiter) { instance_spy(UsageLimiter) }
  let(:inner_provider) { instance_double(LLM::GeminiAdapter) }
  let(:response) do
    LLM::Response.new(text: 'OK', data: { 'ok' => true }, usage: { total_tokens: 75 },
                      model: 'gemini-4-hydrogen', provider: 'gemini')
  end

  def build_provider(operation)
    described_class.new(
      account_id: 'google_1', operation:, provider: inner_provider, usage_limiter:
    )
  end

  it 'blocks pre-flight without calling provider when check! raises QuotaExceededError' do
    allow(usage_limiter).to receive(:check!).and_raise(
      UsageLimiter::QuotaExceededError.new('Limit', current: 151, limit: 150,
                                                    metric: :study_turns, scope: :student)
    )
    allow(inner_provider).to receive(:complete_text)

    expect do
      build_provider(:study_turn).complete_text(
        system: 'S', messages: [{ content: 'Hi', role: 'user' }]
      )
    end.to raise_error(UsageLimiter::QuotaExceededError)
  end

  it 'does not record usage when the underlying provider raises an error' do
    allow(inner_provider).to receive(:complete_json).and_raise(LLM::RequestError, 'HTTP 503')

    begin
      build_provider(:ingestion).complete_json(
        system: 'S', messages: [{ content: 'Hi', role: 'user' }], schema: {}
      )
    rescue LLM::RequestError
      nil
    end
    expect(usage_limiter).not_to have_received(:record!)
  end

  it 'checks ingestions: 1 and records tokens without ingestions for :extraction' do
    allow(inner_provider).to receive(:complete_text).and_return(response)

    build_provider(:extraction).complete_text(
      system: 'S', messages: [{ content: 'Hi', role: 'user' }]
    )

    expect(usage_limiter).to have_received(:record!).with(
      account_id: 'google_1', estimated_tokens: 75, ingestions: 0, study_turns: 0
    )
  end

  it 'checks and records ingestions: 1 plus tokens for :ingestion' do
    allow(inner_provider).to receive(:complete_json).and_return(response)

    build_provider(:ingestion).complete_json(
      system: 'S', messages: [{ role: 'user', content: 'Hi' }], schema: {}
    )

    expect(usage_limiter).to have_received(:record!).with(
      account_id: 'google_1', estimated_tokens: 75, ingestions: 1, study_turns: 0
    )
  end
end
