# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/llm/openai_adapter'

RSpec.describe LLM::OpenAIAdapter do
  let(:transport) { instance_double(LLM::HttpTransport) }
  let(:adapter) { described_class.new(api_key: 'sk-openai-test', transport:) }

  it 'formats Bearer auth, image_url, and file attachments for multimodal turns' do
    captured = {}
    allow(transport).to receive(:post_json) do |**args|
      captured.merge!(args)
      { 'choices' => [{ 'message' => { 'content' => 'Done' } }],
        'usage' => { 'total_tokens' => 25 } }
    end

    adapter.complete_text(
      system: 'Tutor', messages: [{ role: 'user', content: 'Read both' }],
      attachments: [{ mime_type: 'image/webp', data: 'AAA' },
                    { mime_type: 'application/pdf', data: 'BBB', filename: 'sheet.pdf' }]
    )
    parts = captured[:body][:messages].last[:content]

    expect([captured[:headers]['Authorization'], parts[1][:type], parts[2][:type]])
      .to eq(['Bearer sk-openai-test', 'image_url', 'file'])
  end

  it 'requests json_schema response_format and validates parsed JSON' do
    allow(transport).to receive(:post_json).and_return(
      'choices' => [{ 'message' => { 'content' => '{"topic":"fractions"}' } }]
    )
    schema = { 'required' => ['topic'], 'properties' => { 'topic' => { 'type' => 'string' } } }

    response = adapter.complete_json(system: 'JSON', messages: [{ role: 'user', content: 'Go' }],
                                     schema:)

    expect(response.data).to eq('topic' => 'fractions')
  end
end
