# frozen_string_literal: true

require 'json'
require_relative '../app_logger'
require_relative '../llm/resolver'
require_relative '../../models/concept_map'
require_relative '../../models/learning_module'
require_relative '../../models/material'
require_relative '../../models/schema'
require_relative 'concept_map_synthesizer'
require_relative 'markdown_extractor'
require_relative 'pdf_extractor'
require_relative 'pptx_extractor'
require_relative 'unit_checkpoint'

module Ingestion
  # Runs the async material ingestion pipeline for a learning module.
  # Dispatched by `Jobs::Runner.execute_event` for `job_type: "ingest_module"`.
  class Pipeline
    def initialize(store:, llm_provider: nil, transport: nil)
      @store = store
      @llm_provider = llm_provider
      @transport = transport
    end

    # Normalizes every uploaded material to S3, synthesizes `CONCEPT_MAP#v1`,
    # and advances the module stage to `'reviewing_map'`.
    #
    # On any exception, sets stage to `'ingest_failed'` with `ingest_error` and
    # re-raises after logging to CloudWatch.
    def run!(account_id:, module_id:)
      AppLogger.info('ingestion_started', module_id:)
      bundles, synthesized = execute_ingestion(account_id, module_id)
      AppLogger.info('ingestion_completed', material_count: bundles.size, module_id:,
                                            node_count: Array(synthesized['nodes']).size)
    rescue StandardError => e
      AppLogger.error('ingestion_failed', error_class: e.class.name, error_message: e.message,
                                          module_id:)
      LearningModule.new(store: @store).update_stage!(module_id, 'ingest_failed',
                                                      error_message: e.message)
      raise
    end

    private def execute_ingestion(account_id, module_id)
      mod = LearningModule.new(store: @store).find_owned!(module_id, account_id:)
      extraction_provider = resolve_provider(account_id, operation: :extraction)
      synthesis_provider = resolve_provider(account_id, operation: :ingestion)
      bundles = Material.new(store: @store).list(module_id).map do |mat|
        ingest_one(mod, mat, extraction_provider)
      end
      synthesized = synthesize_map(mod, bundles, synthesis_provider)
      finalize_module!(mod, bundles, synthesized)
      [bundles, synthesized]
    end

    private def resolve_provider(account_id, operation:)
      @llm_provider || LLM::Resolver.for_student(
        account_id, operation:, store: @store, transport: @transport
      )
    end

    private def ingest_one(mod, mat, provider)
      checkpoint = UnitCheckpoint.for_material(store: @store, mod:, material: mat)
      cached = checkpoint.fetch_bundle
      return cached if cached

      raw = @store.s3.get_object(bucket: @store.bucket_name, key: mat['raw_s3_key']).body.read
      extracted = extract_by_type(mod, mat, raw, provider, checkpoint)
      bundle_key = checkpoint.save_bundle!(extracted)
      { bundle_key:, extracted:, material: mat }
    end

    private def extract_by_type(mod, mat, raw_bytes, provider, checkpoint)
      case File.extname(mat['filename']).downcase
      when '.pdf' then PdfExtractor.new(llm_provider: provider).extract(raw_bytes:)
      when '.pptx'
        PptxExtractor.new(llm_provider: provider, store: @store).extract(
          account_id: mod['owner_account_id'], checkpoint:,
          material_id: mat['material_id'], module_id: mod['module_id'], raw_bytes:
        )
      else MarkdownExtractor.new.extract(raw_bytes:)
      end
    end

    private def synthesize_map(mod, bundles, provider)
      summary = bundles.map { |b| format_bundle_summary(b) }.join("\n\n")
      material_filenames = bundles.to_h do |b|
        [b[:material]['material_id'].to_s, b[:material]['filename'].to_s]
      end
      ConceptMapSynthesizer.new(llm_provider: provider).synthesize!(
        domain: mod['domain'], material_filenames:, materials_summary: summary, title: mod['title']
      )
    end

    private def format_bundle_summary(bundle)
      active_units = bundle[:extracted]['units'].reject { |u| u['skip_assessment'] }
      units_text = active_units.map { |u| u['markdown'] }.join("\n")
      mat = bundle[:material]
      "### Material #{mat['material_id']} (#{mat['filename']})\n#{units_text}"
    end

    private def finalize_module!(mod, bundles, synthesized)
      roles = Array(synthesized['material_roles']).to_h { |r| [r['material_id'], r['role']] }
      mark_all_ingested!(mod['module_id'], bundles, roles)
      ConceptMap.new(store: @store).save!(mod['module_id'], synthesized)
      LearningModule.new(store: @store).update_stage!(mod['module_id'], 'reviewing_map')
    end

    private def mark_all_ingested!(module_id, bundles, roles)
      mat_repo = Material.new(store: @store)
      bundles.each do |b|
        mat = b[:material]
        role = roles[mat['material_id']] || default_role(mat['filename'])
        mat_repo.mark_ingested!(module_id, mat['material_id'], bundle_s3_key: b[:bundle_key], role:)
      end
    end

    private def default_role(filename)
      case File.extname(filename.to_s).downcase
      when '.pptx' then 'slide_deck'
      when '.pdf' then 'worksheet'
      else 'study_guide'
      end
    end
  end
end
