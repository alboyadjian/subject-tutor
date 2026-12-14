# frozen_string_literal: true

require 'base64'
require_relative '../../models/schema'
require_relative 'pptx_archive'

module Ingestion
  # Extracts `.pptx` slide text, speaker notes, and embedded media in memory
  # using `PptxArchive` and bounded concurrency for vision transcription.
  class PptxExtractor
    MAX_CONCURRENCY = 4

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
      slides = PptxArchive.read_slides(raw_bytes)
      results = process_slides(slides, ctx)
      { 'units' => results.map(&:first), 'vision_calls' => results.count(&:last) }
    end

    private def process_slides(slides, ctx)
      vision_slides = slides.count { |s| !s[:images].empty? && !s[:skip] }
      return slides.map { |slide| process_slide(slide, ctx) } if vision_slides <= 1

      run_concurrently(slides, ctx)
    end

    private def run_concurrently(slides, ctx)
      queue = build_index_queue(slides.size)
      results = Array.new(slides.size)
      workers = Array.new([MAX_CONCURRENCY, slides.size].min) do
        Thread.new { drain_queue(queue, slides, results, ctx) }
      end
      workers.each(&:value)
      results
    end

    private def build_index_queue(count)
      queue = Thread::Queue.new
      count.times { |idx| queue << idx }
      queue.close
      queue
    end

    private def drain_queue(queue, slides, results, ctx)
      while (idx = queue.pop)
        results[idx] = process_slide(slides[idx], ctx)
      end
    rescue StandardError
      queue.clear
      raise
    end

    private def process_slide(slide, ctx)
      assets, attachments = upload_media(slide[:images], ctx)
      markdown, called = build_slide_markdown(slide, attachments)
      [{ 'asset_keys' => assets, 'markdown' => markdown, 'notes' => slide[:notes],
         'skip_assessment' => slide[:skip], 'unit_index' => slide[:num] }, called]
    end

    private def build_slide_markdown(slide, attachments)
      return [slide[:text], false] if attachments.empty? || slide[:skip]

      prompt = "Slide text:\n#{slide[:text]}\nNotes:\n#{slide[:notes]}"
      response = @llm_provider.complete_text(
        system: 'Describe the slide diagram/visual and transcribe any text into Markdown.',
        messages: [{ role: 'user', content: prompt }],
        attachments:, max_tokens: 4096, thinking_level: :minimal
      )
      ["#{slide[:text]}\n\n#{response.text.strip}".strip, true]
    end

    private def upload_media(images, ctx)
      assets = []
      attachments = []
      images.each do |img|
        s3_key = upload_single_media(img, ctx)
        assets << s3_key
        attachments << { data: Base64.strict_encode64(img[:bytes]), mime_type: img[:mime] }
      end
      [assets, attachments]
    end

    private def upload_single_media(img, ctx)
      s3_key = Schema.s3_normalized_asset_key(
        ctx[:account_id], ctx[:module_id], ctx[:material_id], img[:filename]
      )
      @store.s3.put_object(
        bucket: @store.bucket_name, key: s3_key, body: img[:bytes], content_type: img[:mime]
      )
      s3_key
    end
  end
end
