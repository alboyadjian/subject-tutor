# frozen_string_literal: true

require_relative 'provider'

module LLM
  class GeminiAdapter < Provider
    DEFAULT_MODEL = 'gemini-2.5-flash'
    PROVIDER_NAME = 'gemini'
    BASE_URL = 'https://generativelanguage.googleapis.com/v1beta/models'

    def default_model = DEFAULT_MODEL
    def provider_name = PROVIDER_NAME

    def complete_text(system:, messages:, attachments: [], max_tokens: 1024)
      raw = call_api(system:, messages:, attachments:, gen_config: { maxOutputTokens: max_tokens })
      extract_response(raw)
    end

    def complete_json(system:, messages:, schema:, attachments: [], max_tokens: 2048)
      gen_config = { maxOutputTokens: max_tokens, responseMimeType: 'application/json',
                     responseSchema: schema }
      raw = call_api(system:, messages:, attachments:, gen_config:)
      extract_response(raw, schema:)
    end

    def ping!
      call_api(
        system: 'Reply with OK.', messages: [{ role: 'user', content: 'OK' }],
        attachments: [], gen_config: { maxOutputTokens: 1 }, timeout: 10
      )
    end

    private def call_api(system:, messages:, attachments:, gen_config:,
                         timeout: HttpTransport::DEFAULT_TIMEOUT)
      body = { contents: format_contents(messages, attachments), generationConfig: gen_config }
      body[:systemInstruction] = { parts: [{ text: system.to_s }] } unless system.to_s.empty?
      transport.post_json(
        url: "#{BASE_URL}/#{model}:generateContent",
        headers: { 'x-goog-api-key' => api_key }, body:, timeout:
      )
    end

    private def format_contents(messages, attachments)
      norm_msgs = normalize_messages(messages)
      norm_atts = normalize_attachments(attachments)
      norm_msgs.each_with_index.map do |msg, idx|
        parts = [{ text: msg[:content] }]
        if idx == norm_msgs.size - 1 && !norm_atts.empty?
          parts.concat(norm_atts.map { |a| inline_data_part(a) })
        end
        { role: msg[:role] == 'assistant' ? 'model' : 'user', parts: }
      end
    end

    private def inline_data_part(att)
      { inlineData: { mimeType: att[:mime_type], data: att[:encoded] } }
    end

    private def extract_response(raw, schema: nil)
      text = Array(raw.dig('candidates', 0, 'content', 'parts')).map { |p| p['text'] }.join
      raise InvalidResponseError, 'Gemini returned empty text' if text.empty?

      meta = raw['usageMetadata'] || {}
      usage = build_usage(input: meta['promptTokenCount'], output: meta['candidatesTokenCount'],
                          total: meta['totalTokenCount'], fallback_text: text)
      Response.new(text:, data: schema ? parse_json_response!(text, schema) : nil,
                   usage:, model:, provider: PROVIDER_NAME)
    end
  end
end
