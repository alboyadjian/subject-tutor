# frozen_string_literal: true

require 'time'
require_relative '../lib/ulid'
require_relative 'schema'

# Append-only log of student turns stored under `PK = MODULE#<id>`,
# `SK = ATTEMPT#<iso8601>#<attempt_id>`.
class Attempt
  attr_accessor :clock, :store

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def list(module_id, phase: nil)
    items = store.query(
      expression_attribute_values: { ':pk' => Schema.module_pk(module_id), ':p' => 'ATTEMPT#' },
      key_condition_expression: 'PK = :pk AND begins_with(SK, :p)',
      scan_index_forward: true
    )
    return items unless phase

    items.select { |item| item['phase'] == phase.to_s }
  end

  # Writes a new attempt record with `attribute_not_exists(PK)` so existing
  # turns are never overwritten.
  def append!(module_id:, attrs:)
    now = clock.call.utc
    created_at = now.iso8601(3)
    attempt_id = "att_#{Ulid.generate(time: now)}"
    record = build_record(module_id:, attempt_id:, created_at:, attrs:)
    store.put_item(record, condition_expression: 'attribute_not_exists(PK)')
    record
  end

  private def build_record(module_id:, attempt_id:, created_at:, attrs:)
    {
      Schema::PK => Schema.module_pk(module_id),
      Schema::SK => Schema.attempt_sk(created_at, attempt_id),
      'attempt_id' => attempt_id,
      'created_at' => created_at,
      'module_id' => module_id
    }.merge(attempt_metadata(attrs)).merge(attempt_response_fields(attrs)).compact
  end

  private def attempt_metadata(attrs)
    {
      'concept_ids' => Array(attrs[:concept_ids]).map(&:to_s),
      'cycle' => (attrs[:cycle] || 1).to_i,
      'phase' => attrs.fetch(:phase).to_s,
      'prompt_summary' => attrs[:prompt_summary].to_s[0, 500],
      'step_number' => attrs[:step_number].to_i,
      'substage' => attrs[:substage]&.to_s,
      'turn_kind' => attrs[:turn_kind].to_s
    }
  end

  private def attempt_response_fields(attrs)
    {
      'handout_discrepancy_credited' => attrs[:handout_discrepancy_credited] == true,
      'hints_used' => attrs[:hints_used]&.to_i,
      'maths_check_status' => (attrs[:maths_check_status] || 'n/a').to_s,
      'misconception_type' => attrs[:misconception_type]&.to_s,
      'not_sure' => attrs[:not_sure] == true, 'rubric_rating' => attrs.fetch(:rubric_rating).to_f,
      'student_answer' => attrs[:student_answer].to_s,
      'student_working' => attrs[:student_working].to_s,
      'tutor_feedback' => attrs[:tutor_feedback].to_s
    }
  end
end
