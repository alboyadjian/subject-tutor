# frozen_string_literal: true

require_relative '../lib/ulid'
require_relative '../models/schema'

module FeedbackRecordBuilder
  ANONYMOUS = 'anonymous'

  class << self
    def build(account_id:, message:, now:, screen_context:, student_tag:)
      feedback_id = "fb_#{Ulid.generate(time: now)}"
      created_at = now.iso8601
      record = base_attributes(account_id:, created_at:, feedback_id:, message:, student_tag:)
      record['screenContext'] = screen_context unless screen_context.nil?
      attach_gsi2!(record, account_id, created_at, feedback_id) if authenticated?(account_id)
      record
    end

    def build_transition(feedback_id:, now:, remove:, status:, update:)
      assignments = [
        '#status = :status', 'GSI1PK = :gsi1pk', 'triagedAt = :triaged_at', update[:expr]
      ]
      values = { ':gsi1pk' => Schema.feedback_status_gsi1pk(status), ':status' => status,
                 ':triaged_at' => now.iso8601 }.merge(update[:val])
      append_triage_note!(assignments, values, update[:note])
      { expression_attribute_names: { '#status' => 'status' }, expression_attribute_values: values,
        key: { Schema::PK => Schema.feedback_pk(feedback_id),
               Schema::SK => Schema.feedback_meta_sk },
        update_expression: "SET #{assignments.join(', ')} REMOVE #{remove}" }
    end

    private def append_triage_note!(assignments, values, note)
      trimmed = note.to_s.strip
      return if trimmed.empty?

      assignments << 'triageNote = :note'
      values[':note'] = trimmed
    end

    private def authenticated?(account_id)
      cleaned = account_id.to_s.strip
      !cleaned.empty? && cleaned != ANONYMOUS
    end

    private def base_attributes(account_id:, created_at:, feedback_id:, message:, student_tag:)
      is_auth = authenticated?(account_id)
      {
        Schema::PK => Schema.feedback_pk(feedback_id), Schema::SK => Schema.feedback_meta_sk,
        Schema::GSI1PK => Schema.feedback_status_gsi1pk('unaddressed'),
        Schema::GSI1SK => Schema.feedback_gsi1sk(created_at, feedback_id),
        'accountId' => is_auth ? account_id : ANONYMOUS, 'createdAt' => created_at,
        'feedbackId' => feedback_id, 'message' => message, 'status' => 'unaddressed',
        'studentTag' => is_auth ? (student_tag || ANONYMOUS) : ANONYMOUS
      }
    end

    private def attach_gsi2!(record, account_id, created_at, feedback_id)
      record[Schema::GSI2PK] = Schema.student_pk(account_id)
      record[Schema::GSI2SK] = Schema.feedback_gsi2sk(created_at, feedback_id)
    end
  end
end
