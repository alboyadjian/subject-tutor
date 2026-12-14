# frozen_string_literal: true

require_relative 'provider'

module LLM
  class OpenAIAdapter < Provider
    DEFAULT_MODEL = 'gpt-4o-mini'
    PROVIDER_NAME = 'openai'
    ENDPOINT = 'https://api.openai.com/v1/chat/completions'

    def default_model = DEFAULT_MODEL
    def provider_name = PROVIDER_NAME

    def complete_text(system:, messages:, attachments: [], max_tokens: 1024, thinking_level: nil)
      _ = thinking_level
      raw = call_api(body: request_body(system:, messages:, attachments:, max_tokens:))
      extract_response(raw)
    end

    def complete_json(system:, messages:, schema:, attachments: [], **options)
      max_tokens = options.fetch(:max_tokens, 2048)
      body = request_body(system:, messages:, attachments:, max_tokens:)
      body[:response_format] = {
        type: 'json_schema', json_schema: { name: 'response', schema:, strict: false }
      }
      extract_response(call_api(body:), schema:)
    end

    def ping!
      body = request_body(system: 'Reply with OK.', messages: [{ role: 'user', content: 'OK' }],
                          attachments: [], max_tokens: 1)
      call_api(body:, timeout: 10)
    end

    private def request_body(system:, messages:, attachments:, max_tokens:)
      {
        max_completion_tokens: max_tokens,
        messages: format_messages(system, messages, attachments),
        model:
      }
    end

    private def call_api(body:, timeout: HttpTransport::DEFAULT_TIMEOUT)
      transport.post_json(
        url: ENDPOINT, headers: { 'Authorization' => "Bearer #{api_key}" }, body:, timeout:
      )
    end

    private def format_messages(system, messages, attachments)
      formatted = system.to_s.empty? ? [] : [{ role: 'system', content: system.to_s }]
      norm_msgs = normalize_messages(messages)
      norm_atts = normalize_attachments(attachments)
      formatted + norm_msgs.each_with_index.map do |msg, idx|
        content = message_content(msg[:content], idx, norm_msgs.size, norm_atts)
        { role: msg[:role], content: }
      end
    end

    private def message_content(text, idx, total, norm_atts)
      return text unless idx == total - 1 && !norm_atts.empty?

      multimodal_parts(text, norm_atts)
    end

    private def multimodal_parts(text, attachments)
      [{ type: 'text', text: }] + attachments.map { |att| format_attachment_part(att) }
    end

    private def format_attachment_part(att)
      if att[:mime_type] == 'application/pdf'
        { type: 'file', file: { filename: att[:filename],
                                file_data: "data:application/pdf;base64,#{att[:encoded]}" } }
      else
        { type: 'image_url',
          image_url: { url: "data:#{att[:mime_type]};base64,#{att[:encoded]}" } }
      end
    end

    private def extract_response(raw, schema: nil)
      text = raw.dig('choices', 0, 'message', 'content').to_s
      raise InvalidResponseError, 'OpenAI returned empty text' if text.empty?

      raw_usage = raw['usage'] || {}
      usage = build_usage(input: raw_usage['prompt_tokens'], output: raw_usage['completion_tokens'],
                          total: raw_usage['total_tokens'], fallback_text: text)
      Response.new(text:, data: schema ? parse_json_response!(text, schema) : nil,
                   usage:, model:, provider: PROVIDER_NAME)
    end
  end
end
