# frozen_string_literal: true

require 'rexml/document'
require 'stringio'
require 'zip'

module Ingestion
  # Reads `.pptx` slide text, speaker notes, and embedded image bytes into plain
  # in-memory hashes so downstream extraction can run safely across threads.
  module PptxArchive
    BOILERPLATE_PATTERN = /\b(cc\s*by(?:-nc|-sa|-nd)?|creative commons|thank you|thanks for)\b/i
    IMAGE_MIME = { '.jpg' => 'image/jpeg', '.jpeg' => 'image/jpeg',
                   '.png' => 'image/png', '.webp' => 'image/webp' }.freeze

    class << self
      # Returns an ordered array of slide hashes `{ images:, notes:, num:, skip:, text: }`.
      def read_slides(raw_bytes)
        slides = []
        Zip::File.open_buffer(StringIO.new(raw_bytes)) do |zip|
          slides = slide_entries(zip).each_with_index.map do |entry, idx|
            read_single_slide(zip, entry, idx + 1)
          end
        end
        slides
      end

      private def slide_entries(zip)
        zip.glob('ppt/slides/slide*.xml').sort_by { |e| e.name[/(\d+)\.xml\z/, 1].to_i }
      end

      private def read_single_slide(zip, entry, num)
        text = extract_xml_text(entry.get_input_stream.read)
        rels = read_slide_rels(zip, entry.name)
        notes = read_notes_text(zip, rels[:notes])
        images = read_images(zip, rels[:images])
        { images:, notes:, num:, skip: text.match?(BOILERPLATE_PATTERN) && images.empty?, text: }
      end

      private def read_images(zip, image_paths)
        image_paths.filter_map do |path|
          entry = zip.find_entry(path)
          next unless entry

          { bytes: entry.get_input_stream.read, filename: File.basename(path),
            mime: IMAGE_MIME.fetch(File.extname(path).downcase, 'image/png') }
        end
      end

      private def read_slide_rels(zip, slide_name)
        rels_path = "#{slide_name.sub('ppt/slides/', 'ppt/slides/_rels/')}.rels"
        entry = zip.find_entry(rels_path)
        return { images: [], notes: nil } unless entry

        collect_rel_targets(REXML::Document.new(entry.get_input_stream.read))
      end

      private def collect_rel_targets(doc)
        images = []
        notes = nil
        doc.elements.each('Relationships/Relationship') do |rel|
          target = rel.attributes['Target'].to_s.sub(%r{\A\.\./}, 'ppt/')
          type = rel.attributes['Type'].to_s
          images << target if type.end_with?('/image')
          notes = target if type.end_with?('/notesSlide')
        end
        { images:, notes: }
      end

      private def read_notes_text(zip, notes_path)
        return '' unless notes_path

        entry = zip.find_entry(notes_path)
        entry ? extract_xml_text(entry.get_input_stream.read) : ''
      end

      private def extract_xml_text(xml_str)
        texts = []
        REXML::Document.new(xml_str).elements.each('//a:t') do |node|
          texts << node.text.to_s unless node.text.to_s.strip.empty?
        end
        texts.join("\n")
      end
    end
  end
end
