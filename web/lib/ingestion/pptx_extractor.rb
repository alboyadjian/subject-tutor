# frozen_string_literal: true

require 'base64'
require 'rexml/document'
require 'stringio'
require 'zip'
require_relative '../../models/schema'

module Ingestion
  # Extracts `.pptx` slide text, speaker notes, and embedded media in memory
  # using `rubyzip`.
  class PptxExtractor
    BOILERPLATE_PATTERN = /\b(cc\s*by(?:-nc|-sa|-nd)?|creative commons|thank you|thanks for)\b/i
    IMAGE_MIME = { '.jpg' => 'image/jpeg', '.jpeg' => 'image/jpeg',
                   '.png' => 'image/png', '.webp' => 'image/webp' }.freeze

    def initialize(llm_provider:, store:)
      @llm_provider = llm_provider
      @store = store
    end

    # Returns `{ 'units' => [...], 'vision_calls' => Integer }`.
    #
    # Uploads `ppt/media/*` images to S3 and invokes vision only on slides with
    # images. Marks text-only license or thank-you slides `skip_assessment: true`.
    def extract(account_id:, material_id:, module_id:, raw_bytes:)
      ctx = { account_id:, material_id:, module_id: }
      results = []
      Zip::File.open_buffer(StringIO.new(raw_bytes)) do |zip|
        results = slide_entries(zip).each_with_index.map do |entry, idx|
          process_slide(zip, entry, idx + 1, ctx)
        end
      end
      { 'units' => results.map(&:first), 'vision_calls' => results.count(&:last) }
    end

    private def slide_entries(zip)
      zip.glob('ppt/slides/slide*.xml').sort_by { |e| e.name[/(\d+)\.xml\z/, 1].to_i }
    end

    private def process_slide(zip, entry, num, ctx)
      text = extract_xml_text(entry.get_input_stream.read)
      rels = read_slide_rels(zip, entry.name)
      notes = read_notes_text(zip, rels[:notes])
      skip = text.match?(BOILERPLATE_PATTERN) && rels[:images].empty?
      assets, attachments = upload_media(zip, rels[:images], ctx)
      markdown, called = build_slide_markdown(text, notes, attachments, skip)
      [{ 'asset_keys' => assets, 'markdown' => markdown, 'notes' => notes,
         'skip_assessment' => skip, 'unit_index' => num }, called]
    end

    private def build_slide_markdown(text, notes, attachments, skip)
      return [text, false] if attachments.empty? || skip

      response = @llm_provider.complete_text(
        system: 'Describe the slide diagram/visual and transcribe any text into Markdown.',
        messages: [{ role: 'user', content: "Slide text:\n#{text}\nNotes:\n#{notes}" }],
        attachments:
      )
      ["#{text}\n\n#{response.text.strip}".strip, true]
    end

    private def upload_media(zip, image_paths, ctx)
      assets = []
      attachments = []
      image_paths.each do |path|
        uploaded = upload_single_media(zip, path, ctx)
        next unless uploaded

        assets << uploaded[:s3_key]
        attachments << uploaded[:attachment]
      end
      [assets, attachments]
    end

    private def upload_single_media(zip, path, ctx)
      entry = zip.find_entry(path)
      return nil unless entry

      bytes = entry.get_input_stream.read
      mime = IMAGE_MIME.fetch(File.extname(path).downcase, 'image/png')
      s3_key = Schema.s3_normalized_asset_key(
        ctx[:account_id], ctx[:module_id], ctx[:material_id], File.basename(path)
      )
      @store.s3.put_object(bucket: @store.bucket_name, key: s3_key, body: bytes, content_type: mime)
      { attachment: { data: Base64.strict_encode64(bytes), mime_type: mime }, s3_key: }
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
