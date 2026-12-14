# frozen_string_literal: true

require 'json'
require_relative 'errors'
require_relative 'http_transport'
require_relative 'schema_validator'

module LLM
  class Provider
    attr_reader :api_key, :model, :transport

    def initialize(api_key:, model: nil, transport: nil)
      cleaned_key = api_key.to_s.strip
      if cleaned_key.empty? || cleaned_key == 'REPLACE_ME'
        raise AuthenticationError, 'LLM API key is missing or unconfigured'
      end

      @api_key = cleaned_key
      @model = model.to_s.strip.empty? ? default_model : model.to_s.strip
      @transport = transport || HttpTransport.new
    end

    def default_model = raise(NotImplementedError)
    def provider_name = raise(NotImplementedError)

    def complete_text(system:, messages:, attachments: [], max_tokens: 1024, _thinking_level: nil)
      raise NotImplementedError
    end

    def complete_json(system:, messages:, schema:, attachments: [], max_tokens: 2048)
      raise NotImplementedError
    end

    def ping! = raise(NotImplementedError)

    private def normalize_messages(messages)
      Array(messages).map do |msg|
        { role: (msg[:role] || msg['role']).to_s, content: (msg[:content] || msg['content']).to_s }
      end
    end

    private def normalize_attachments(attachments)
      Array(attachments).map do |att|
        {
          encoded: (att[:data] || att['data']).to_s,
          filename: (att[:filename] || att['filename'] || 'attachment').to_s,
          mime_type: (att[:mime_type] || att['mime_type']).to_s
        }
      end
    end

    private def parse_json_response!(raw_text, schema)
      cleaned = raw_text.to_s.strip.sub(/\A```(?:json)?\s*/i, '').sub(/\s*```\z/, '')
      SchemaValidator.validate!(JSON.parse(cleaned), schema)
    rescue JSON::ParserError => e
      raise InvalidResponseError, "Invalid JSON from #{provider_name}: #{e.message}"
    end

    private def build_usage(input: nil, output: nil, total: nil, fallback_text: '')
      in_tok = input.to_i
      out_tok = output ? output.to_i : (fallback_text.to_s.length / 4.0).ceil
      tot_tok = total ? total.to_i : (in_tok + out_tok)
      { input_tokens: in_tok, output_tokens: out_tok, total_tokens: tot_tok }
    end
  end
end
