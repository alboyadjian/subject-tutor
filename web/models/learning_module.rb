# frozen_string_literal: true

require 'time'
require_relative '../lib/ulid'
require_relative 'schema'

class LearningModule
  class NotFoundError < StandardError; end
  class ForbiddenError < StandardError; end
  class ValidationError < ArgumentError; end

  STAGES = %w[
    draft ingesting ingest_failed reviewing_map diagnostic gap_filling capstone complete enrichment
  ].freeze
  FROZEN_STAGES = %w[diagnostic gap_filling capstone complete enrichment].freeze

  attr_accessor :clock, :store

  def self.frozen_materials?(mod)
    FROZEN_STAGES.include?(mod['stage'])
  end

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def list_for_student(account_id)
    store.query(
      expression_attribute_values: { ':gsi1pk' => Schema.student_pk(account_id) },
      index_name: Schema::GSI1_NAME,
      key_condition_expression: 'GSI1PK = :gsi1pk',
      scan_index_forward: false
    )
  end

  def find_owned!(module_id, account_id:)
    item = store.get_item(consistent_read: true, partition_key: Schema.module_pk(module_id),
                          sort_key: Schema.module_meta_sk)
    raise NotFoundError, "Learning module not found: #{module_id}" unless item
    return item if item['owner_account_id'] == account_id

    raise ForbiddenError, 'You do not have access to this learning module.'
  end

  def create!(account_id:, subject:, title:)
    cleaned_title = title.to_s.strip
    raise ValidationError, 'Module title is required.' if cleaned_title.empty?

    now = clock.call.utc
    module_id = "mod_#{Ulid.generate(time: now)}"
    record = build_record(account_id:, module_id:, now:, subject:, title: cleaned_title)
    store.put_item(record)
    record
  end

  def update_stage!(module_id, stage, error_message: nil)
    raise ValidationError, "Invalid stage: #{stage}" unless STAGES.include?(stage)

    values = { ':now' => clock.call.utc.iso8601, ':stage' => stage }
    expr = 'SET stage = :stage, updated_at = :now'
    expr = append_ingest_error(expr, values, error_message)
    store.update_item(
      expression_attribute_values: values,
      key: { Schema::PK => Schema.module_pk(module_id), Schema::SK => Schema.module_meta_sk },
      update_expression: expr
    )
  end

  def record_diagnostic_complete!(
    module_id, diagnostic_score:, next_stage:, content_score: nil, skill_score: nil
  )
    unless %w[gap_filling capstone].include?(next_stage)
      raise ValidationError, "Invalid post-diagnostic stage: #{next_stage}"
    end

    values = { ':now' => clock.call.utc.iso8601, ':score' => diagnostic_score.to_i,
               ':stage' => next_stage }
    expr = append_subscores('SET stage = :stage, diagnostic_score = :score, updated_at = :now',
                            values, content_score:, skill_score:)
    update_meta_item(module_id, expr, values)
  end

  private def update_meta_item(module_id, update_expression, expression_attribute_values)
    store.update_item(
      expression_attribute_values:,
      key: { Schema::PK => Schema.module_pk(module_id), Schema::SK => Schema.module_meta_sk },
      update_expression:
    )
  end

  private def append_subscores(expr, values, content_score:, skill_score:)
    parts = [expr]
    unless content_score.nil?
      values[':cs'] = content_score.to_i
      parts << 'diagnostic_content_score = :cs'
    end
    unless skill_score.nil?
      values[':ss'] = skill_score.to_i
      parts << 'diagnostic_skill_score = :ss'
    end
    parts.join(', ')
  end

  private def append_ingest_error(expr, values, error_message)
    if error_message
      values[':err'] = error_message.to_s[0, 500]
      "#{expr}, ingest_error = :err"
    else
      "#{expr} REMOVE ingest_error"
    end
  end

  private def build_record(account_id:, module_id:, now:, subject:, title:)
    created_at = now.iso8601
    {
      Schema::PK => Schema.module_pk(module_id), Schema::SK => Schema.module_meta_sk,
      Schema::GSI1PK => Schema.student_pk(account_id),
      Schema::GSI1SK => Schema.module_gsi1sk(subject['subject_id'], created_at),
      'active_concept_map_version' => 'v1', 'created_at' => created_at,
      'domain' => subject['domain'], 'module_id' => module_id,
      'owner_account_id' => account_id, 'stage' => 'draft',
      'subject_id' => subject['subject_id'], 'title' => title, 'updated_at' => created_at
    }
  end
end
