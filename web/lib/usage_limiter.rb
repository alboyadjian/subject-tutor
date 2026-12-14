# frozen_string_literal: true

require 'time'
require_relative '../models/schema'

# Enforces per-student and global daily AI usage limits using atomic DynamoDB
# counters with a 30-day TTL (`TTL_SECONDS`).
class UsageLimiter
  class QuotaExceededError < StandardError
    attr_reader :current, :limit, :metric, :scope

    def initialize(message, current:, limit:, metric:, scope:)
      @current = current
      @limit = limit
      @metric = metric
      @scope = scope
      super(message)
    end
  end

  TTL_SECONDS = 30 * 24 * 60 * 60
  METRICS = %i[study_turns ingestions estimated_tokens].freeze

  attr_accessor :clock, :store

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def student_limits
    {
      estimated_tokens: env_limit('DAILY_STUDENT_TOKENS_LIMIT', 500_000),
      ingestions: env_limit('DAILY_STUDENT_INGESTIONS_LIMIT', 10),
      study_turns: env_limit('DAILY_STUDENT_TURNS_LIMIT', 150)
    }
  end

  def global_limits
    {
      estimated_tokens: env_limit('DAILY_GLOBAL_TOKENS_LIMIT', 15_000_000),
      ingestions: env_limit('DAILY_GLOBAL_INGESTIONS_LIMIT', 300),
      study_turns: env_limit('DAILY_GLOBAL_TURNS_LIMIT', 5_000)
    }
  end

  # Atomically increments daily student and global counters, then raises
  # `QuotaExceededError` if any limit is exceeded. Returns `{ bypassed: true }`
  # without writing when `byok: true`.
  def consume!(account_id:, byok: false, estimated_tokens: 0, ingestions: 0, study_turns: 0)
    return { bypassed: true } if byok

    deltas = { estimated_tokens:, ingestions:, study_turns: }
    student_attrs = increment_usage(Schema.student_pk(account_id), deltas)
    global_attrs = increment_usage(Schema.meta_pk, deltas)

    enforce_limits!(:student, student_attrs, student_limits)
    enforce_limits!(:global, global_attrs, global_limits)
    { bypassed: false, global: global_attrs, student: student_attrs }
  end

  # Adds post-call token usage to the student and global daily counters.
  # No-ops when `byok: true` or `tokens <= 0`.
  def record_tokens!(account_id:, tokens:, byok: false)
    return if byok || tokens.to_i <= 0

    deltas = { estimated_tokens: tokens.to_i, ingestions: 0, study_turns: 0 }
    increment_usage(Schema.student_pk(account_id), deltas)
    increment_usage(Schema.meta_pk, deltas)
    nil
  end

  def current_usage(account_id:)
    item = store.get_item(
      consistent_read: true,
      partition_key: Schema.student_pk(account_id),
      sort_key: Schema.usage_sk(today_key)
    ) || {}
    METRICS.to_h { |metric| [metric, item[metric.to_s].to_i] }
  end

  private def today_key
    clock.call.utc.strftime('%Y-%m-%d')
  end

  private def env_limit(key, default_value)
    raw = ENV.fetch(key, nil).to_s.strip
    raw.empty? ? default_value : raw.to_i
  end

  private def increment_usage(partition_key, deltas)
    now = clock.call.utc
    response = store.update_item(
      expression_attribute_values: build_update_values(deltas, now),
      key: { Schema::PK => partition_key, Schema::SK => Schema.usage_sk(today_key) },
      return_values: 'ALL_NEW',
      update_expression: build_update_expression
    )
    response.attributes || {}
  end

  private def build_update_values(deltas, now)
    {
      ':ingestions' => deltas[:ingestions].to_i,
      ':tokens' => deltas[:estimated_tokens].to_i,
      ':ttl' => now.to_i + TTL_SECONDS,
      ':turns' => deltas[:study_turns].to_i
    }
  end

  private def build_update_expression
    'ADD study_turns :turns, ingestions :ingestions, estimated_tokens :tokens ' \
      'SET ttl_epoch = if_not_exists(ttl_epoch, :ttl)'
  end

  private def enforce_limits!(scope, attributes, limits)
    limits.each do |metric, limit|
      current = attributes[metric.to_s].to_i
      next unless current > limit

      raise QuotaExceededError.new(
        friendly_message(scope), current:, limit:, metric:, scope:
      )
    end
  end

  private def friendly_message(scope)
    if scope == :global
      'The shared AI tutor is taking a breather for today. Please try again tomorrow, ' \
        'or ask a parent to add a personal BYOK key in Settings.'
    else
      'You have done lots of studying today! Take a break until tomorrow, ' \
        'or ask a parent to add a personal BYOK key in Settings.'
    end
  end
end
