# frozen_string_literal: true

require 'aws-sdk-s3'
require 'json'
require_relative '../../models/schema'

module Ingestion
  # Persists per-unit and per-material extraction checkpoints in S3 and
  # DynamoDB so retried ingestion jobs resume without re-running finished pages.
  class UnitCheckpoint
    CACHED_STATUSES = %w[extracted ingested].freeze

    def self.for_material(store:, mod:, material:)
      new(store:, account_id: mod['owner_account_id'], module_id: mod['module_id'], material:)
    end

    # Formats a material's `ingestion_status` badge, adding saved-unit counts
    # while multi-slide extraction is in progress.
    def self.status_badge(material)
      total = material['total_units'].to_i
      extracting = material['ingestion_status'] == 'extracting' && total.positive?
      return material['ingestion_status'].to_s unless extracting

      done = (material['completed_units'] || {}).size
      "extracting (#{done}/#{total} saved)"
    end

    # Returns a human-readable progress string for `GET /modules/:id/status`
    # while `stage == 'ingesting'`.
    def self.progress_label(materials)
      active = materials.find do |mat|
        mat['ingestion_status'] == 'extracting' && mat['total_units'].to_i.positive?
      end
      if active
        done = (active['completed_units'] || {}).size
        return "Reading #{active['filename']} (#{done} of #{active['total_units']} pages ready)…"
      end
      return 'Building your Concept map…' if all_extracted?(materials)

      'Reading your uploaded Materials…'
    end

    def self.all_extracted?(materials)
      !materials.empty? && materials.all? { |m| CACHED_STATUSES.include?(m['ingestion_status']) }
    end

    def initialize(store:, account_id:, module_id:, material:)
      @store = store
      @account_id = account_id
      @module_id = module_id
      @material = material
      @completed_units = (material['completed_units'] || {}).dup
      @mutex = Mutex.new
    end

    def completed?(unit_index) = @mutex.synchronize { @completed_units[unit_index.to_s] == true }

    # Marks the material `'extracting'` and records `total_units`, preserving
    # any `completed_units` saved during a prior failed attempt.
    def start!(total_units)
      @store.update_item(
        expression_attribute_names: { '#st' => 'ingestion_status' },
        expression_attribute_values: { ':empty' => {}, ':st' => 'extracting',
                                       ':tot' => total_units.to_i },
        key: material_key,
        update_expression: 'SET #st = :st, total_units = :tot, ' \
                           'completed_units = if_not_exists(completed_units, :empty)'
      )
    end

    # Returns the cached unit hash from S3 if marked completed, or `nil` when
    # uncached or unreadable.
    def fetch_unit(unit_index)
      return nil unless completed?(unit_index)

      read_s3_json(unit_key(unit_index))&.fetch('unit', nil)
    end

    # Saves one extracted unit to S3 and atomically marks `completed_units.<n>`
    # in DynamoDB.
    def save_unit!(unit_index, unit)
      put_s3_json(unit_key(unit_index), 'unit' => unit)
      @store.update_item(
        expression_attribute_names: { '#u' => unit_index.to_s },
        expression_attribute_values: { ':done' => true },
        key: material_key,
        update_expression: 'SET completed_units.#u = :done'
      )
      @mutex.synchronize { @completed_units[unit_index.to_s] = true }
    end

    # Returns `{ bundle_key:, extracted:, material: }` from S3 when the
    # material already finished extraction, or `nil` otherwise.
    def fetch_bundle
      return nil unless CACHED_STATUSES.include?(@material['ingestion_status'])

      bundle_key = existing_bundle_key
      extracted = read_s3_json(bundle_key)
      extracted ? { bundle_key:, extracted:, material: @material } : nil
    end

    # Writes the normalized `bundle.json` to S3 and marks the material
    # `'extracted'` in DynamoDB before Concept map synthesis runs.
    def save_bundle!(extracted)
      bundle_key = default_bundle_key
      put_s3_json(bundle_key, extracted)
      @store.update_item(
        expression_attribute_names: { '#st' => 'ingestion_status' },
        expression_attribute_values: { ':b' => bundle_key, ':st' => 'extracted',
                                       ':tot' => Array(extracted['units']).size },
        key: material_key,
        update_expression: 'SET #st = :st, bundle_s3_key = :b, total_units = :tot'
      )
      bundle_key
    end

    private def material_key
      { Schema::PK => Schema.module_pk(@module_id),
        Schema::SK => Schema.material_sk(@material['material_id']) }
    end

    private def unit_key(unit_index)
      Schema.s3_normalized_unit_key(@account_id, @module_id, @material['material_id'], unit_index)
    end

    private def existing_bundle_key
      key = @material['bundle_s3_key'].to_s
      key.empty? ? default_bundle_key : key
    end

    private def default_bundle_key
      Schema.s3_normalized_bundle_key(@account_id, @module_id, @material['material_id'])
    end

    private def put_s3_json(key, payload)
      @store.s3.put_object(bucket: @store.bucket_name, key:, body: JSON.generate(payload),
                           content_type: 'application/json')
    end

    private def read_s3_json(key)
      JSON.parse(@store.s3.get_object(bucket: @store.bucket_name, key:).body.read)
    rescue Aws::S3::Errors::ServiceError, JSON::ParserError
      nil
    end
  end
end
