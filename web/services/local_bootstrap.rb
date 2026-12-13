# frozen_string_literal: true

require_relative '../lib/config'
require_relative '../models/schema'

class LocalBootstrap
  TABLE_ATTRIBUTES = [
    { attribute_name: Schema::PK, attribute_type: 'S' },
    { attribute_name: Schema::SK, attribute_type: 'S' },
    { attribute_name: Schema::GSI1PK, attribute_type: 'S' },
    { attribute_name: Schema::GSI1SK, attribute_type: 'S' },
    { attribute_name: Schema::GSI2PK, attribute_type: 'S' },
    { attribute_name: Schema::GSI2SK, attribute_type: 'S' }
  ].freeze

  TABLE_KEY_SCHEMA = [
    { attribute_name: Schema::PK, key_type: 'HASH' },
    { attribute_name: Schema::SK, key_type: 'RANGE' }
  ].freeze

  TABLE_GSIS = [
    { index_name: Schema::GSI1_NAME,
      key_schema: [
        { attribute_name: Schema::GSI1PK, key_type: 'HASH' },
        { attribute_name: Schema::GSI1SK, key_type: 'RANGE' }
      ],
      projection: { projection_type: 'ALL' } },
    { index_name: Schema::GSI2_NAME,
      key_schema: [
        { attribute_name: Schema::GSI2PK, key_type: 'HASH' },
        { attribute_name: Schema::GSI2SK, key_type: 'RANGE' }
      ],
      projection: { projection_type: 'ALL' } }
  ].freeze

  CORS_RULES = [{
    allowed_headers: ['*'],
    allowed_methods: %w[PUT GET],
    allowed_origins: %w[http://127.0.0.1:9292 http://localhost:9292],
    expose_headers: ['ETag'],
    max_age_seconds: 3600
  }].freeze

  attr_accessor :store

  def initialize(store:)
    self.store = store
  end

  def call
    verify_local_endpoints!
    ensure_table
    ensure_bucket
    ensure_kms_key
    nil
  end

  private def verify_local_endpoints!
    endpoints = [Config.dynamodb_endpoint, Config.s3_endpoint, Config.kms_endpoint]
    return if endpoints.all? { |endpoint| Config.local_endpoint?(endpoint) }

    raise 'ensure_local_resources! only runs against localhost / 127.0.0.1 endpoints'
  end

  private def ensure_table
    store.dynamodb.describe_table(table_name: store.table_name)
  rescue Aws::DynamoDB::Errors::ResourceNotFoundException
    create_table
  end

  private def create_table
    store.dynamodb.create_table(
      attribute_definitions: TABLE_ATTRIBUTES, billing_mode: 'PAY_PER_REQUEST',
      global_secondary_indexes: TABLE_GSIS, key_schema: TABLE_KEY_SCHEMA,
      table_name: store.table_name
    )
    store.dynamodb.wait_until(:table_exists, table_name: store.table_name)
    store.dynamodb.update_time_to_live(
      table_name: store.table_name,
      time_to_live_specification: { attribute_name: Schema::TTL_ATTR, enabled: true }
    )
  end

  private def ensure_bucket
    create_bucket_if_missing
    store.s3.put_bucket_cors(
      bucket: store.bucket_name,
      cors_configuration: { cors_rules: CORS_RULES }
    )
  end

  private def create_bucket_if_missing
    store.s3.head_bucket(bucket: store.bucket_name)
  rescue Aws::S3::Errors::NotFound, Aws::S3::Errors::NoSuchBucket
    create_options = { bucket: store.bucket_name }
    if Config.aws_region != 'us-east-1'
      create_options[:create_bucket_configuration] = { location_constraint: Config.aws_region }
    end

    store.s3.create_bucket(**create_options)
  end

  private def ensure_kms_key
    key_id = store.kms_key_id
    alias_name = key_id.start_with?('alias/') ? key_id : "alias/#{key_id}"
    return if store.kms.list_aliases.aliases.any? { |entry| entry.alias_name == alias_name }

    create_byok_key(alias_name)
  end

  private def create_byok_key(alias_name)
    key_response = store.kms.create_key(
      description: "LocalStack BYOK KMS key for #{store.table_name}",
      key_spec: 'SYMMETRIC_DEFAULT',
      key_usage: 'ENCRYPT_DECRYPT'
    )

    store.kms.create_alias(alias_name:, target_key_id: key_response.key_metadata.key_id)
  end
end
