# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/llm/gemini_adapter'

RSpec.describe LLM::GeminiAdapter do
  let(:transport) { instance_double(LLM::HttpTransport) }
  let(:adapter) { described_class.new(api_key: 'gem-secret', transport:) }

  it 'sends x-goog-api-key header and multimodal inlineData attachments' do
    captured = {}
    allow(transport).to receive(:post_json) do |**args|
      captured.merge!(args)
      { 'candidates' => [{ 'content' => { 'parts' => [{ 'text' => 'Answer' }] } }],
        'usageMetadata' => { 'totalTokenCount' => 12 } }
    end

    response = adapter.complete_text(
      system: 'Tutor', messages: [{ role: 'user', content: 'Check slide' }],
      attachments: [{ mime_type: 'application/pdf', data: 'JVBERi0=' }]
    )

    expect([captured[:headers]['x-goog-api-key'],
            captured[:body][:contents][0][:parts][1][:inlineData][:mimeType],
            response.text]).to eq(['gem-secret', 'application/pdf', 'Answer'])
  end

  it 'parses and validates structured JSON output with thinkingConfig' do
    captured = {}
    allow(transport).to receive(:post_json) do |**args|
      captured.merge!(args)
      { 'candidates' => [{ 'content' => { 'parts' => [{ 'text' => '{"score":3}' }] } }] }
    end
    schema = { 'required' => ['score'], 'properties' => { 'score' => { 'type' => 'integer' } } }

    response = adapter.complete_json(
      system: 'Grade', messages: [{ role: 'user', content: 'Hi' }],
      schema:, thinking_level: :medium
    )

    expect([response.data, captured[:body].dig(:generationConfig, :thinkingConfig, :thinkingLevel),
            adapter.model]).to eq([{ 'score' => 3 }, 'MEDIUM', 'gemini-3.5-flash-lite'])
  end

  it 'runs ping! with coerced LOW thinkingLevel on gemini-4-hydrogen' do
    captured = {}
    h_adapter = described_class.new(api_key: 'gem-secret', model: 'gemini-4-hydrogen', transport:)
    allow(transport).to receive(:post_json) do |**args|
      captured.merge!(args)
      { 'candidates' => [{ 'content' => { 'parts' => [{ 'text' => 'OK' }] } }] }
    end

    h_adapter.ping!

    expect([captured[:body].dig(:generationConfig, :maxOutputTokens),
            captured[:body].dig(:generationConfig, :thinkingConfig, :thinkingLevel)])
      .to eq([16, 'LOW'])
  end

  it 'adds thinking headroom to maxOutputTokens for non-ping calls' do
    captured = {}
    allow(transport).to receive(:post_json) do |**args|
      captured.merge!(args)
      { 'candidates' => [{ 'content' => { 'parts' => [{ 'text' => '{"score":3}' }] } }] }
    end
    schema = { 'required' => ['score'], 'properties' => { 'score' => { 'type' => 'integer' } } }

    adapter.complete_json(system: 'Grade', messages: [{ role: 'user', content: 'Hi' }],
                          schema:, thinking_level: :medium)

    expect(captured[:body].dig(:generationConfig, :maxOutputTokens)).to eq(10_240)
  end

  it 'skips thought parts and includes finishReason when visible text is empty' do
    allow(transport).to receive(:post_json).and_return(
      'candidates' => [{ 'content' => { 'parts' => [{ 'text' => 'internal', 'thought' => true }] },
                         'finishReason' => 'MAX_TOKENS' }]
    )

    expect { adapter.complete_text(system: 'T', messages: [{ role: 'user', content: 'Hi' }]) }
      .to raise_error(LLM::InvalidResponseError, /finishReason: MAX_TOKENS/)
  end
end
