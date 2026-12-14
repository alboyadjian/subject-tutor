# frozen_string_literal: true

require 'json'
require_relative 'provider'

module LLM
  class AnthropicAdapter < Provider
    DEFAULT_MODEL = 'claude-3-5-haiku-latest'
    PROVIDER_NAME = 'anthropic'
    ENDPOINT = 'https://api.anthropic.com/v1/messages'
    ANTHROPIC_VERSION = '2023-06-01'

    def default_model = DEFAULT_MODEL
    def provider_name = PROVIDER_NAME

    def complete_text(system:, messages:, attachments: [], max_tokens: 1024, thinking_level: nil)
      _ = thinking_level
      raw = call_api(system:, messages:, attachments:, max_tokens:)
      extract_response(raw)
    end

    def complete_json(system:, messages:, schema:, attachments: [], **options)
      max_tokens = options.fetch(:max_tokens, 2048)
      json_system = "#{system}\n\nRespond ONLY with valid JSON matching:\n#{JSON.generate(schema)}"
      raw = call_api(system: json_system.strip, messages:, attachments:, max_tokens:)
      extract_response(raw, schema:)
    end

    def ping!
      call_api(
        system: 'Reply with OK.', messages: [{ role: 'user', content: 'OK' }],
        attachments: [], max_tokens: 1, timeout: 10
      )
    end

    private def call_api(system:, messages:, attachments:, max_tokens:,
                         timeout: HttpTransport::DEFAULT_TIMEOUT)
      body = { max_tokens:, messages: format_messages(messages, attachments), model: }
      body[:system] = system.to_s unless system.to_s.empty?
      headers = { 'anthropic-version' => ANTHROPIC_VERSION, 'x-api-key' => api_key }
      transport.post_json(url: ENDPOINT, headers:, body:, timeout:)
    end

    private def format_messages(messages, attachments)
      norm_msgs = normalize_messages(messages)
      norm_atts = normalize_attachments(attachments)
      norm_msgs.each_with_index.map do |msg, idx|
        last_with_atts = idx == norm_msgs.size - 1 && !norm_atts.empty?
        content = last_with_atts ? multimodal_parts(msg[:content], norm_atts) : msg[:content]
        { role: msg[:role] == 'assistant' ? 'assistant' : 'user', content: }
      end
    end

    private def multimodal_parts(text, attachments)
      parts = attachments.map do |att|
        block_type = att[:mime_type] == 'application/pdf' ? 'document' : 'image'
        { type: block_type,
          source: { type: 'base64', media_type: att[:mime_type], data: att[:encoded] } }
      end
      parts << { type: 'text', text: }
    end

    private def extract_response(raw, schema: nil)
      text = extract_text(raw)
      raw_usage = raw['usage'] || {}
      usage = build_usage(input: raw_usage['input_tokens'], output: raw_usage['output_tokens'],
                          fallback_text: text)
      Response.new(text:, data: schema ? parse_json_response!(text, schema) : nil,
                   usage:, model:, provider: PROVIDER_NAME)
    end

    private def extract_text(raw)
      text = Array(raw['content']).select { |b| b['type'] == 'text' }.map { |b| b['text'] }.join
      raise InvalidResponseError, 'Anthropic returned empty text' if text.empty?

      text
    end
  end
end
