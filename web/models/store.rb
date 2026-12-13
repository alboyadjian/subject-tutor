# frozen_string_literal: true

require 'aws-sdk-dynamodb'
require 'aws-sdk-kms'
require 'aws-sdk-s3'
require_relative '../lib/config'
require_relative '../services/local_bootstrap'
require_relative 'schema'

class Store
  OPTIONAL_WRITE_KEYS = %i[
    condition_expression
    expression_attribute_names
    expression_attribute_values
    return_values
  ].freeze

  OPTIONAL_QUERY_KEYS = %i[
    expression_attribute_names
    index_name
    limit
    scan_index_forward
  ].freeze

  attr_accessor :bucket_name, :kms_key_id, :table_name
  # rubocop:disable Naming/VariableNumber
  attr_writer :dynamodb, :kms, :s3

  def initialize(
    bucket_name: Config.materials_bucket,
    dynamodb: nil,
    kms: nil,
    s3: nil, # rubocop:disable Naming/MethodParameterName
    table_name: Config.app_table
  )
    self.bucket_name = bucket_name
    self.dynamodb = dynamodb
    self.kms = kms
    self.kms_key_id = Config.byok_kms_key_id
    self.s3 = s3
    self.table_name = table_name
  end

  def dynamodb
    @dynamodb ||= Aws::DynamoDB::Client.new(
      Config.aws_client_options(endpoint: Config.dynamodb_endpoint)
    )
  end

  def s3
    @s3 ||= Aws::S3::Client.new(
      Config.aws_client_options(endpoint: Config.s3_endpoint, force_path_style: true)
    )
  end
  # rubocop:enable Naming/VariableNumber

  def kms
    @kms ||= Aws::KMS::Client.new(
      Config.aws_client_options(endpoint: Config.kms_endpoint)
    )
  end

  def put_item(record_attributes, extra_arguments = {})
    Schema.assert_no_pii!(record_attributes)
    request_payload = { item: record_attributes, table_name: }
    request_payload.merge!(extra_arguments.slice(*OPTIONAL_WRITE_KEYS).compact)
    dynamodb.put_item(**request_payload)
  end

  def update_item(key:, update_expression:, **extra_arguments)
    Schema.assert_no_pii_in_update!(
      expression_attribute_names: extra_arguments[:expression_attribute_names],
      expression_attribute_values: extra_arguments[:expression_attribute_values],
      update_expression:
    )

    request_payload = { key:, table_name:, update_expression: }
    request_payload.merge!(extra_arguments.slice(*OPTIONAL_WRITE_KEYS).compact)
    dynamodb.update_item(**request_payload)
  end

  def batch_write_items(records)
    records.each { |record_attributes| Schema.assert_no_pii!(record_attributes) }
    records.each_slice(25) do |slice|
      requests = slice.map { |record| { put_request: { item: record } } }
      dynamodb.batch_write_item(request_items: { table_name => requests })
    end
  end

  def get_item(partition_key:, sort_key:, consistent_read: false)
    dynamodb.get_item(
      consistent_read:,
      key: { Schema::PK => partition_key, Schema::SK => sort_key },
      table_name:
    ).item
  end

  def delete_item(partition_key:, sort_key:)
    dynamodb.delete_item(
      key: { Schema::PK => partition_key, Schema::SK => sort_key },
      table_name:
    )
  end

  def query(expression_attribute_values:, key_condition_expression:, **extra_arguments)
    request_payload = { expression_attribute_values:, key_condition_expression:, table_name: }
    request_payload.merge!(extra_arguments.slice(*OPTIONAL_QUERY_KEYS).compact)
    dynamodb.query(**request_payload).items
  end

  def ensure_local_resources!
    LocalBootstrap.new(store: self).call
  end
end
