# frozen_string_literal: true

require 'aws-sdk-s3'
require 'time'
require_relative '../lib/ulid'
require_relative 'learning_module'
require_relative 'schema'

class Material
  class FrozenError < StandardError; end
  class ValidationError < ArgumentError; end

  ROLES = %w[study_guide slide_deck worksheet notes].freeze
  ALLOWED_EXTENSIONS = %w[.md .txt .pdf .pptx].freeze
  MAX_BYTES = 25 * 1024 * 1024

  attr_accessor :clock, :store

  def self.sanitize_filename(raw_name)
    base = File.basename(raw_name.to_s.strip).gsub(/[^A-Za-z0-9._-]/, '_')
    base.empty? ? 'material.txt' : base[0, 120]
  end

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def list(module_id)
    store.query(
      expression_attribute_values: { ':pk' => Schema.module_pk(module_id), ':p' => 'MATERIAL#' },
      key_condition_expression: 'PK = :pk AND begins_with(SK, :p)'
    )
  end

  def find!(module_id, material_id)
    item = store.get_item(consistent_read: true, partition_key: Schema.module_pk(module_id),
                          sort_key: Schema.material_sk(material_id))
    item || raise(LearningModule::NotFoundError, "Material not found: #{material_id}")
  end

  def create_upload!(mod:, filename:, mime_type:, byte_size:)
    assert_mutable!(mod)
    clean_name = validate_upload!(filename, byte_size)
    material_id = "mat_#{Ulid.generate(time: clock.call.utc)}"
    s3_key = Schema.s3_raw_material_key(
      mod['owner_account_id'], mod['module_id'], material_id, clean_name
    )
    record = build_record(mod, material_id, filename: clean_name, mime_type:,
                                            byte_size:, s3_key:, status: 'pending')
    store.put_item(record)
    { material: record, upload_url: presigned_put_url(s3_key, mime_type) }
  end

  def mark_uploaded!(module_id, material_id)
    store.update_item(
      expression_attribute_names: { '#st' => 'ingestion_status' },
      expression_attribute_values: { ':st' => 'uploaded' },
      key: { Schema::PK => Schema.module_pk(module_id),
             Schema::SK => Schema.material_sk(material_id) },
      update_expression: 'SET #st = :st'
    )
  end

  def create_note!(mod:, title:, content:)
    assert_mutable!(mod)
    text = content.to_s.strip
    raise ValidationError, 'Note content cannot be empty.' if text.empty?

    material_id, filename, s3_key = upload_note_object(mod, title, text)
    record = build_record(mod, material_id, filename:, mime_type: 'text/markdown',
                                            byte_size: text.bytesize, s3_key:, status: 'uploaded')
    store.put_item(record)
    record
  end

  def mark_ingested!(module_id, material_id, bundle_s3_key:, role:)
    key = { Schema::PK => Schema.module_pk(module_id), Schema::SK => Schema.material_sk(material_id) }
    store.update_item(
      expression_attribute_names: { '#st' => 'ingestion_status', '#rl' => 'role' },
      expression_attribute_values: { ':b' => bundle_s3_key, ':r' => role, ':st' => 'ingested' },
      key:, update_expression: 'SET #st = :st, #rl = :r, bundle_s3_key = :b'
    )
  end

  private def upload_note_object(mod, title, text)
    material_id = "mat_#{Ulid.generate(time: clock.call.utc)}"
    filename = "#{self.class.sanitize_filename(title.to_s.empty? ? 'notes' : title)}.md"
    s3_key = Schema.s3_raw_material_key(
      mod['owner_account_id'], mod['module_id'], material_id, filename
    )
    store.s3.put_object(bucket: store.bucket_name, key: s3_key, body: text,
                        content_type: 'text/markdown')
    [material_id, filename, s3_key]
  end

  private def assert_mutable!(mod)
    frozen = LearningModule.frozen_materials?(mod)
    raise FrozenError, 'Materials are frozen once Diagnostic begins.' if frozen
  end

  private def validate_upload!(filename, byte_size)
    clean_name = self.class.sanitize_filename(filename)
    ext = File.extname(clean_name).downcase
    raise ValidationError, "Unsupported file type: #{ext}" unless ALLOWED_EXTENSIONS.include?(ext)
    raise ValidationError, 'File exceeds 25 MB limit.' if byte_size.to_i > MAX_BYTES

    clean_name
  end

  def presigned_put_url(s3_key, mime_type)
    Aws::S3::Presigner.new(client: store.s3).presigned_url(
      :put_object, bucket: store.bucket_name, key: s3_key,
                   content_type: mime_type.to_s, expires_in: 900
    )
  end

  private def build_record(mod, material_id, attrs)
    {
      Schema::PK => Schema.module_pk(mod['module_id']),
      Schema::SK => Schema.material_sk(material_id),
      'byte_size' => attrs[:byte_size].to_i, 'created_at' => clock.call.utc.iso8601,
      'filename' => attrs[:filename], 'ingestion_status' => attrs[:status],
      'material_id' => material_id, 'mime_type' => attrs[:mime_type].to_s,
      'module_id' => mod['module_id'], 'raw_s3_key' => attrs[:s3_key]
    }
  end
end
