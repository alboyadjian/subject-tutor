# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/llm/schema_validator'

RSpec.describe LLM::SchemaValidator do
  let(:schema) do
    {
      'properties' => {
        'items' => { 'items' => { 'type' => 'string' }, 'type' => 'array' },
        'status' => { 'enum' => %w[ready gap], 'type' => 'string' }
      },
      'required' => %w[status items],
      'type' => 'object'
    }
  end

  it 'returns valid payloads unchanged' do
    payload = { 'items' => ['fraction'], 'status' => 'ready' }

    expect(described_class.validate!(payload, schema)).to eq(payload)
  end

  it 'raises InvalidResponseError when a required key is missing' do
    expect { described_class.validate!({ 'items' => [] }, schema) }
      .to raise_error(LLM::InvalidResponseError, /Missing required key 'status'/)
  end

  it 'raises InvalidResponseError when an enum value is invalid' do
    expect { described_class.validate!({ 'items' => [], 'status' => 'other' }, schema) }
      .to raise_error(LLM::InvalidResponseError, /is not in/)
  end

  it 'raises InvalidResponseError when an array item has the wrong type' do
    expect { described_class.validate!({ 'items' => [123], 'status' => 'gap' }, schema) }
      .to raise_error(LLM::InvalidResponseError, /Expected string at \$\.items\[0\]/)
  end
end
