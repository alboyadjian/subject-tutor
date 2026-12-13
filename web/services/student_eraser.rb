# frozen_string_literal: true

require_relative '../models/allowlist'
require_relative '../models/schema'
require_relative 'student_erasure_plan'

class StudentEraser
  class NotFoundError < StandardError; end

  attr_accessor :store

  def initialize(store:)
    self.store = store
  end

  def resolve_account_id(identifier)
    raw = identifier.to_s.strip
    return raw if raw.start_with?('google_')
    return lookup_by_email(raw) if raw.include?('@')

    lookup_by_tag(raw)
  end

  def erase!(identifier, dry_run: false)
    account_id = resolve_account_id(identifier)
    plan = StudentErasurePlan.new(account_id:, identifier:, store:)
    delete_keys = plan.delete_keys
    storage_keys = plan.storage_keys
    feedback_keys = plan.feedback_keys

    execute_erasure(delete_keys, feedback_keys, storage_keys) unless dry_run
    build_summary(account_id, dry_run, delete_keys, storage_keys, feedback_keys)
  end

  private def execute_erasure(delete_keys, feedback_keys, storage_keys)
    delete_storage_objects(storage_keys)
    anonymize_feedback(feedback_keys)
    batch_delete_keys(delete_keys)
  end

  private def build_summary(account_id, dry_run, delete_keys, storage_keys, feedback_keys)
    {
      account_id:,
      anonymized_feedback_count: feedback_keys.size,
      deleted_dynamodb_count: delete_keys.size,
      deleted_s3_count: storage_keys.size,
      dry_run:
    }
  end

  private def lookup_by_email(email)
    item = store.get_item(
      consistent_read: true,
      partition_key: Schema.email_hmac_pk(Allowlist.digest(email)),
      sort_key: Schema.account_sk
    )
    raise NotFoundError, 'No account matched that email' unless item

    item.fetch('account_id')
  end

  private def lookup_by_tag(student_tag)
    plan = StudentErasurePlan.new(account_id: nil, identifier: student_tag, store:)
    matches = plan.scan_table(
      expression_attribute_values: { ':sk' => Schema.profile_sk, ':tag' => student_tag },
      filter_expression: 'SK = :sk AND student_tag = :tag'
    )
    raise NotFoundError, "No account matched tag #{student_tag}" if matches.empty?

    matches.first.fetch(Schema::PK).delete_prefix('STUDENT#')
  end

  private def delete_storage_objects(storage_keys)
    storage_keys.each_slice(1000) do |batch|
      store.s3.delete_objects(
        bucket: store.bucket_name,
        delete: { objects: batch.map { |key| { key: } }, quiet: true }
      )
    end
  end

  private def anonymize_feedback(feedback_keys)
    feedback_keys.each do |key|
      store.update_item(
        expression_attribute_values: { ':erased' => '[erased]' },
        key:,
        update_expression: 'SET accountId = :erased, studentTag = :erased REMOVE GSI2PK, GSI2SK'
      )
    end
  end

  private def batch_delete_keys(delete_keys)
    delete_keys.each_slice(25) do |slice|
      requests = slice.map { |key| { delete_request: { key: } } }
      store.dynamodb.batch_write_item(request_items: { store.table_name => requests })
    end
  end
end
