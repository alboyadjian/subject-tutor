# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/llm/anthropic_adapter'

RSpec.describe LLM::AnthropicAdapter do
  let(:transport) { instance_double(LLM::HttpTransport) }
  let(:adapter) { described_class.new(api_key: 'sk-ant-test', transport:) }

  it 'formats x-api-key header and document/image content blocks' do
    captured = {}
    allow(transport).to receive(:post_json) do |**args|
      captured.merge!(args)
      { 'content' => [{ 'type' => 'text', 'text' => 'Clear' }],
        'usage' => { 'input_tokens' => 10, 'output_tokens' => 5 } }
    end

    adapter.complete_text(
      system: 'Tutor', messages: [{ role: 'user', content: 'Inspect' }],
      attachments: [{ mime_type: 'application/pdf', data: 'PDF' },
                    { mime_type: 'image/png', data: 'PNG' }]
    )
    blocks = captured[:body][:messages].last[:content]

    expect([captured[:headers]['x-api-key'], blocks[0][:type], blocks[1][:type]])
      .to eq(%w[sk-ant-test document image])
  end

  it 'strips markdown fences and validates JSON output' do
    allow(transport).to receive(:post_json).and_return(
      'content' => [{ 'type' => 'text', 'text' => "```json\n{\"ok\":true}\n```" }]
    )
    schema = { 'required' => ['ok'], 'properties' => { 'ok' => { 'type' => 'boolean' } } }

    response = adapter.complete_json(system: 'JSON', messages: [{ role: 'user', content: 'Go' }],
                                     schema:)

    expect(response.data).to eq('ok' => true)
  end
end
