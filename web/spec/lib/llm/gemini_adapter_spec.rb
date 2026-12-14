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

  it 'parses and validates structured JSON output' do
    allow(transport).to receive(:post_json).and_return(
      'candidates' => [{ 'content' => { 'parts' => [{ 'text' => '{"score":3}' }] } }]
    )
    schema = { 'required' => ['score'], 'properties' => { 'score' => { 'type' => 'integer' } } }

    response = adapter.complete_json(system: 'Grade', messages: [{ role: 'user', content: 'Hi' }],
                                     schema:)

    expect(response.data).to eq('score' => 3)
  end

  it 'runs a 1-token ping!' do
    allow(transport).to receive(:post_json).and_return(
      'candidates' => [{ 'content' => { 'parts' => [{ 'text' => 'OK' }] } }]
    )

    expect(adapter.ping!).to be_truthy
  end
end
