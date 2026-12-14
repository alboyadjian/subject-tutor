# frozen_string_literal: true

require_relative 'provider'

module LLM
  # Calls Google Gemini's `generateContent` API.
  #
  # Uses `DEFAULT_MODEL` (`gemini-3.5-flash-lite`) for live study turns and
  # `INGESTION_MODEL` (`gemini-4-hydrogen`) for Concept map synthesis, selected
  # in `LLM::Resolver`.
  class GeminiAdapter < Provider
    DEFAULT_MODEL = 'gemini-3.5-flash-lite'
    INGESTION_MODEL = 'gemini-4-hydrogen'
    PROVIDER_NAME = 'gemini'
    BASE_URL = 'https://generativelanguage.googleapis.com/v1beta/models'

    def default_model = DEFAULT_MODEL
    def provider_name = PROVIDER_NAME

    # Sends a text completion request with `thinkingLevel` (default `:low`).
    def complete_text(system:, messages:, attachments: [], max_tokens: 1024, thinking_level: :low)
      gen_config = build_gen_config(max_tokens:, thinking_level:)
      raw = call_api(system:, messages:, attachments:, gen_config:)
      extract_response(raw)
    end

    # Sends a structured JSON request validated against `schema`.
    # Accepts `max_tokens:` (default `2048`) and `thinking_level:` (default `:low`).
    def complete_json(system:, messages:, schema:, attachments: [], **options)
      max_tokens = options.fetch(:max_tokens, 2048)
      thinking_level = options.fetch(:thinking_level, :low)
      gen_config = build_gen_config(max_tokens:, thinking_level:).merge(
        responseMimeType: 'application/json', responseSchema: schema
      )
      raw = call_api(system:, messages:, attachments:, gen_config:)
      extract_response(raw, schema:)
    end

    # Verifies the API key with minimal thinking and a 16-token budget so
    # reasoning tokens do not exhaust `maxOutputTokens` on Gemini 3/4.
    def ping!
      call_api(
        system: 'Reply with OK.', messages: [{ role: 'user', content: 'OK' }],
        attachments: [], gen_config: build_gen_config(max_tokens: 16, thinking_level: :minimal),
        timeout: 10
      )
    end

    private def build_gen_config(max_tokens:, thinking_level:)
      config = { maxOutputTokens: max_tokens }
      level = normalize_thinking_level(thinking_level)
      config[:thinkingConfig] = { thinkingLevel: level } if level
      config
    end

    private def normalize_thinking_level(thinking_level)
      return nil if thinking_level.nil? || !model.match?(/\Agemini-[34]/)

      level = thinking_level.to_s.strip.upcase
      return nil if level.empty?

      model.start_with?('gemini-4') && level == 'MINIMAL' ? 'LOW' : level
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
