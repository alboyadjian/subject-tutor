# frozen_string_literal: true

module Ingestion
  class MarkdownExtractor
    def extract(raw_bytes:, **_ignored)
      text = raw_bytes.to_s.dup.force_encoding('UTF-8').scrub
      units = split_sections(text).each_with_index.map { |sec, idx| build_unit(sec, idx + 1) }
      { 'units' => units, 'vision_calls' => 0 }
    end

    private def build_unit(section, unit_index)
      {
        'asset_keys' => [],
        'markdown' => section.strip,
        'notes' => '',
        'skip_assessment' => false,
        'unit_index' => unit_index
      }
    end

    private def split_sections(text)
      parts = text.split(/(?=^##\s+)/).reject { |part| part.strip.empty? }
      parts.empty? ? [text] : parts
    end
  end
end
