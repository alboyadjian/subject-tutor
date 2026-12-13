# frozen_string_literal: true

require_relative '../models/allowlist'
require_relative '../models/schema'

class StudentErasurePlan
  attr_accessor :account_id, :identifier, :store

  def initialize(account_id:, identifier:, store:)
    self.account_id = account_id
    self.identifier = identifier
    self.store = store
  end

  def delete_keys
    student_keys = query_partition_keys(Schema.student_pk(account_id))
    profile_key = { Schema::PK => Schema.student_pk(account_id), Schema::SK => Schema.profile_sk }
    non_profile_student = student_keys.reject { |key| key == profile_key }

    (non_profile_student + owned_module_keys + email_lookup_keys + [profile_key]).uniq
  end

  def feedback_keys
    items = store.query(
      expression_attribute_values: { ':gsi2pk' => Schema.student_pk(account_id) },
      index_name: Schema::GSI2_NAME,
      key_condition_expression: 'GSI2PK = :gsi2pk'
    )
    items.map { |entry| { Schema::PK => entry[Schema::PK], Schema::SK => entry[Schema::SK] } }
  end

  def storage_keys
    prefix = Schema.s3_student_prefix(account_id)
    keys = []
    token = nil

    loop do
      response = fetch_object_page(prefix, token)
      keys.concat(response.contents.map(&:key))
      token = response.next_continuation_token
      break unless response.is_truncated
    end
    keys
  end

  def scan_table(expression_attribute_values:, filter_expression:)
    results = []
    start_key = nil

    loop do
      response = scan_page(expression_attribute_values, filter_expression, start_key)
      results.concat(response.items)
      start_key = response.last_evaluated_key
      break unless start_key
    end
    results
  end

  private def fetch_object_page(prefix, token)
    store.s3.list_objects_v2(
      bucket: store.bucket_name, continuation_token: token, prefix:
    )
  end

  private def scan_page(expression_attribute_values, filter_expression, start_key)
    store.dynamodb.scan(
      exclusive_start_key: start_key,
      expression_attribute_values:,
      filter_expression:,
      table_name: store.table_name
    )
  end

  private def query_partition_keys(partition_key)
    items = store.query(
      expression_attribute_values: { ':pk' => partition_key },
      key_condition_expression: 'PK = :pk'
    )
    items.map { |entry| { Schema::PK => entry[Schema::PK], Schema::SK => entry[Schema::SK] } }
  end

  private def owned_module_keys
    module_headers = store.query(
      expression_attribute_values: { ':gsi1pk' => Schema.student_pk(account_id) },
      index_name: Schema::GSI1_NAME,
      key_condition_expression: 'GSI1PK = :gsi1pk'
    )
    module_headers.flat_map { |header| query_partition_keys(header[Schema::PK]) }
  end

  private def email_lookup_keys
    matches = scan_table(
      expression_attribute_values: { ':aid' => account_id, ':sk' => Schema.account_sk },
      filter_expression: 'SK = :sk AND account_id = :aid'
    )
    keys = matches.map { |entry| { Schema::PK => entry[Schema::PK], Schema::SK => entry[Schema::SK] } }
    if identifier.to_s.include?('@')
      keys << { Schema::PK => Schema.email_hmac_pk(Allowlist.digest(identifier)),
                Schema::SK => Schema.account_sk }
    end
    keys.uniq
  end
end
