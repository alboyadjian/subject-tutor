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
  UPDATE_EXPRESSION = 'ADD study_turns :turns, ingestions :ingestions, estimated_tokens :tokens ' \
                      'SET ttl_epoch = if_not_exists(ttl_epoch, :ttl)'
  FRIENDLY_MESSAGES = {
    global: 'The shared AI tutor is taking a breather for today. Please try again tomorrow, ' \
            'or ask a parent to add a personal BYOK key in Settings.',
    student: 'You have done lots of studying today! Take a break until tomorrow, ' \
             'or ask a parent to add a personal BYOK key in Settings.'
  }.freeze

  attr_accessor :clock, :store

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def student_limits
    { estimated_tokens: env_limit('DAILY_STUDENT_TOKENS_LIMIT', 500_000),
      ingestions: env_limit('DAILY_STUDENT_INGESTIONS_LIMIT', 10),
      study_turns: env_limit('DAILY_STUDENT_TURNS_LIMIT', 150) }
  end

  def global_limits
    { estimated_tokens: env_limit('DAILY_GLOBAL_TOKENS_LIMIT', 15_000_000),
      ingestions: env_limit('DAILY_GLOBAL_INGESTIONS_LIMIT', 300),
      study_turns: env_limit('DAILY_GLOBAL_TURNS_LIMIT', 5_000) }
  end

  # Verifies that adding `deltas` stays within student and global daily limits
  # without mutating DynamoDB. Returns `{ bypassed: true }` when `byok: true`.
  def check!(account_id:, byok: false, **deltas)
    return { bypassed: true } if byok

    norm = normalize_deltas(**deltas)
    student = projected_usage(Schema.student_pk(account_id), norm)
    global = projected_usage(Schema.meta_pk, norm)
    enforce_all!(student:, global:)
  end

  # Atomically increments daily student and global counters after a call
  # succeeds without raising. Returns `{ bypassed: true }` when `byok: true` or
  # all deltas are zero or negative.
  def record!(account_id:, byok: false, **deltas)
    norm = normalize_deltas(**deltas)
    return { bypassed: true } if byok || norm.values.none?(&:positive?)

    { bypassed: false, global: increment_usage(Schema.meta_pk, norm),
      student: increment_usage(Schema.student_pk(account_id), norm) }
  end

  # Atomically increments daily student and global counters, then raises
  # `QuotaExceededError` if any limit is exceeded. Returns `{ bypassed: true }`
  # without writing when `byok: true`.
  def consume!(account_id:, byok: false, **deltas)
    return { bypassed: true } if byok

    norm = normalize_deltas(**deltas)
    student = increment_usage(Schema.student_pk(account_id), norm)
    global = increment_usage(Schema.meta_pk, norm)
    enforce_all!(student:, global:)
  end

  # Adds post-call token usage to the student and global daily counters.
  # No-ops when `byok: true` or `tokens <= 0`.
  def record_tokens!(account_id:, tokens:, byok: false)
    record!(account_id:, byok:, estimated_tokens: tokens.to_i)
    nil
  end

  def current_usage(account_id:)
    item = fetch_usage(Schema.student_pk(account_id))
    METRICS.to_h { |metric| [metric, item[metric.to_s].to_i] }
  end

  private def today_key = clock.call.utc.strftime('%Y-%m-%d')

  private def env_limit(key, default_value)
    raw = ENV.fetch(key, nil).to_s.strip
    raw.empty? ? default_value : raw.to_i
  end

  private def normalize_deltas(estimated_tokens: 0, ingestions: 0, study_turns: 0)
    { estimated_tokens: estimated_tokens.to_i, ingestions: ingestions.to_i,
      study_turns: study_turns.to_i }
  end

  private def fetch_usage(partition_key)
    store.get_item(consistent_read: true, partition_key:,
                   sort_key: Schema.usage_sk(today_key)) || {}
  end

  private def projected_usage(partition_key, deltas)
    item = fetch_usage(partition_key)
    METRICS.to_h { |metric| [metric.to_s, item[metric.to_s].to_i + deltas[metric]] }
  end

  private def increment_usage(partition_key, deltas)
    values = { ':ingestions' => deltas[:ingestions], ':tokens' => deltas[:estimated_tokens],
               ':ttl' => clock.call.utc.to_i + TTL_SECONDS, ':turns' => deltas[:study_turns] }
    store.update_item(
      expression_attribute_values: values,
      key: { Schema::PK => partition_key, Schema::SK => Schema.usage_sk(today_key) },
      return_values: 'ALL_NEW', update_expression: UPDATE_EXPRESSION
    ).attributes || {}
  end

  private def enforce_all!(student:, global:)
    enforce_limits!(:student, student, student_limits)
    enforce_limits!(:global, global, global_limits)
    { bypassed: false, global:, student: }
  end

  private def enforce_limits!(scope, attributes, limits)
    limits.each do |metric, limit|
      current = attributes[metric.to_s].to_i
      next unless current > limit

      msg = FRIENDLY_MESSAGES.fetch(scope)
      raise QuotaExceededError.new(msg, current:, limit:, metric:, scope:)
    end
  end
end
