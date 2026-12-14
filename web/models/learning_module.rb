# frozen_string_literal: true

require 'time'
require_relative '../lib/ulid'
require_relative 'schema'

class LearningModule
  class NotFoundError < StandardError; end
  class ForbiddenError < StandardError; end
  class ValidationError < ArgumentError; end

  STAGES = %w[draft ingesting ingest_failed reviewing_map diagnostic gap_filling capstone
              complete enrichment].freeze
  FROZEN_STAGES = %w[diagnostic gap_filling capstone complete enrichment].freeze

  attr_accessor :clock, :store

  def self.frozen_materials?(mod) = FROZEN_STAGES.include?(mod['stage'])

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

  def create!(account_id:, subject:, title:, shared: true, source_module_id: nil)
    cleaned_title = title.to_s.strip
    raise ValidationError, 'Module title is required.' if cleaned_title.empty?

    now = clock.call.utc
    module_id = "mod_#{Ulid.generate(time: now)}"
    record = build_record(
      account_id:, module_id:, now:, shared: shared == true,
      source_module_id:, subject:, title: cleaned_title
    )
    store.put_item(record)
    record
  end

  def update_stage!(module_id, stage, error_message: nil)
    raise ValidationError, "Invalid stage: #{stage}" unless STAGES.include?(stage)

    values = { ':now' => clock.call.utc.iso8601, ':stage' => stage }
    expr = append_ingest_error('SET stage = :stage, updated_at = :now', values, error_message)
    update_meta_item(module_id, expr, values)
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
    { ':cs' => ['diagnostic_content_score', content_score],
      ':ss' => ['diagnostic_skill_score', skill_score] }.each do |placeholder, (attr, val)|
      next unless val

      values[placeholder] = val.to_i
      parts << "#{attr} = #{placeholder}"
    end
    parts.join(', ')
  end

  private def append_ingest_error(expr, values, error_message)
    return "#{expr} REMOVE ingest_error" unless error_message

    values[':err'] = error_message.to_s[0, 500]
    "#{expr}, ingest_error = :err"
  end

  private def build_record(attrs)
    created_at = attrs[:now].iso8601
    base_record(attrs, created_at).merge(shared_fields(attrs, created_at)).compact
  end

  private def base_record(attrs, created_at)
    subject = attrs[:subject]
    {
      Schema::PK => Schema.module_pk(attrs[:module_id]), Schema::SK => Schema.module_meta_sk,
      Schema::GSI1PK => Schema.student_pk(attrs[:account_id]),
      Schema::GSI1SK => Schema.module_gsi1sk(subject['subject_id'], created_at),
      'active_concept_map_version' => 'v1', 'created_at' => created_at,
      'domain' => subject['domain'], 'module_id' => attrs[:module_id],
      'owner_account_id' => attrs[:account_id], 'stage' => 'draft',
      'subject_id' => subject['subject_id'], 'title' => attrs[:title], 'updated_at' => created_at
    }
  end

  private def shared_fields(attrs, created_at)
    fields = { 'shared' => attrs[:shared], 'source_module_id' => attrs[:source_module_id] }
    return fields unless attrs[:shared] && attrs[:source_module_id].nil?

    fields.merge(Schema::GSI2PK => Schema.study_group_pk,
                 Schema::GSI2SK => Schema.module_gsi1sk(attrs[:subject]['subject_id'], created_at))
  end
end
