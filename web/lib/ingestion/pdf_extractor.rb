# frozen_string_literal: true

require 'base64'
require 'pdf-reader'
require 'stringio'

module Ingestion
  # Extracts PDF pages at zero vision tokens when the embedded text layer is
  # clean, and falls back to multimodal PDF transcription when any page fails
  # `needs_vision?`.
  class PdfExtractor
    MIN_CLEAN_CHARS = 25
    CONTROL_CHAR_PATTERN = /[\x00-\x08\x0B\x0C\x0E-\x1F]/
    GARBLED_FRACTION_PATTERN = %r{//|/\s*\+}

    def initialize(llm_provider:)
      @llm_provider = llm_provider
    end

    # Returns `{ 'units' => [...], 'vision_calls' => Integer }`.
    # Sends the whole PDF to vision transcription once if any page triggers
    # `needs_vision?`, so visual rendering overrides corrupted text streams.
    def extract(raw_bytes:, **_ignored)
      pages = PDF::Reader.new(StringIO.new(raw_bytes.to_s)).pages.map { |p| p.text.to_s }
      return transcribe_via_vision(raw_bytes, pages.size) if pages.any? { |txt| needs_vision?(txt) }

      { 'units' => build_text_units(pages), 'vision_calls' => 0 }
    end

    # Returns true when a page's embedded text requires multimodal vision:
    # - fewer than `MIN_CLEAN_CHARS` characters after stripping whitespace
    # - control characters or garbled fraction slashes (`//`, `/ +`)
    # - less than 35% ASCII alphanumeric characters
    def needs_vision?(text)
      stripped = text.strip
      return true if stripped.length < MIN_CLEAN_CHARS || garbled?(stripped)

      alnum = stripped.scan(/[A-Za-z0-9]/).size
      alnum.to_f / stripped.length < 0.35
    end

    private def garbled?(stripped)
      stripped.match?(CONTROL_CHAR_PATTERN) || stripped.match?(GARBLED_FRACTION_PATTERN)
    end

    private def build_text_units(pages)
      pages.each_with_index.map do |txt, idx|
        { 'asset_keys' => [], 'markdown' => txt.strip, 'notes' => '',
          'skip_assessment' => false, 'unit_index' => idx + 1 }
      end
    end

    private def transcribe_via_vision(raw_bytes, page_count)
      response = @llm_provider.complete_text(
        system: vision_system_prompt,
        messages: [{ role: 'user', content: "Transcribe all #{page_count} page(s) cleanly." }],
        attachments: [{ data: Base64.strict_encode64(raw_bytes), mime_type: 'application/pdf' }],
        max_tokens: 8192,
        thinking_level: :minimal
      )
      units = [{ 'asset_keys' => [], 'markdown' => response.text.strip, 'notes' => '',
                 'skip_assessment' => false, 'unit_index' => 1 }]
      { 'units' => units, 'vision_calls' => 1 }
    end

    private def vision_system_prompt
      'Transcribe this PDF into clean Markdown with $...$ / $$...$$ LaTeX for maths. ' \
        'Trust the visual rendering over any corrupted embedded text stream.'
    end
  end
end
