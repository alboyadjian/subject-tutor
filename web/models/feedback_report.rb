# frozen_string_literal: true

require 'time'
require_relative '../services/feedback_rate_limiter'
require_relative '../services/feedback_record_builder'
require_relative '../services/screen_context_sanitizer'
require_relative 'schema'

class FeedbackReport
  class ValidationError < StandardError; end
  class RateLimitError < StandardError; end
  class NotFoundError < StandardError; end

  ANONYMOUS = FeedbackRecordBuilder::ANONYMOUS
  HOURLY_RATE_LIMIT = FeedbackRateLimiter::HOURLY_LIMIT
  MAX_CONTEXT_BYTES = ScreenContextSanitizer::MAX_CONTEXT_BYTES
  MAX_MESSAGE_LENGTH = 2000
  VALID_DISMISS_REASONS = %w[duplicate noise noted].freeze
  VALID_STATUSES = %w[unaddressed triaged dismissed].freeze

  attr_accessor :clock, :store

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def submit!(message:, account_id: nil, client_ip: nil, screen_context: nil, student_tag: nil)
    trimmed_message = validate_message!(message)
    sanitized_context = sanitize_context!(screen_context)
    now = clock.call.utc
    enforce_rate_limit!(account_id:, client_ip:, now:)
    record = FeedbackRecordBuilder.build(
      account_id:, message: trimmed_message, now:, screen_context: sanitized_context, student_tag:
    )
    store.put_item(record)
    record
  end

  def list(limit: nil, status: 'unaddressed')
    raise ArgumentError, "Invalid status: #{status}" unless VALID_STATUSES.include?(status)

    store.query(
      expression_attribute_values: { ':gsi1pk' => Schema.feedback_status_gsi1pk(status) },
      index_name: Schema::GSI1_NAME, key_condition_expression: 'GSI1PK = :gsi1pk',
      limit:, scan_index_forward: true
    )
  end

  def find!(feedback_id)
    item = store.get_item(
      consistent_read: true, partition_key: Schema.feedback_pk(feedback_id),
      sort_key: Schema.feedback_meta_sk
    )
    raise NotFoundError, "Feedback report not found: #{feedback_id}" unless item

    item
  end

  def resolve!(feedback_id, issue_number:, note: nil)
    parsed_issue = parse_issue_number!(issue_number)
    find!(feedback_id)
    transition_status!(
      feedback_id:, note:, remove: 'dismissReason', status: 'triaged',
      update: { expr: 'githubIssueNumber = :issue_number',
                val: { ':issue_number' => parsed_issue } }
    )
  end

  def dismiss!(feedback_id, reason:, note: nil)
    unless VALID_DISMISS_REASONS.include?(reason)
      raise ArgumentError, "Invalid dismiss reason: #{reason}"
    end

    find!(feedback_id)
    transition_status!(
      feedback_id:, note:, remove: 'githubIssueNumber', status: 'dismissed',
      update: { expr: 'dismissReason = :reason', val: { ':reason' => reason } }
    )
  end

  private def validate_message!(message)
    trimmed = message.to_s.strip
    raise ValidationError, 'Please enter a feedback message.' if trimmed.empty?
    if trimmed.length > MAX_MESSAGE_LENGTH
      raise ValidationError, "Feedback message must be #{MAX_MESSAGE_LENGTH} characters or fewer."
    end

    trimmed
  end

  private def sanitize_context!(screen_context)
    return nil if screen_context.nil?

    ScreenContextSanitizer.sanitize!(screen_context)
  rescue ArgumentError => e
    raise ValidationError, e.message
  end

  private def enforce_rate_limit!(account_id:, client_ip:, now:)
    FeedbackRateLimiter.new(store:).check!(account_id:, client_ip:, now:)
  rescue FeedbackRateLimiter::ExceededError => e
    raise RateLimitError, e.message
  end

  private def parse_issue_number!(issue_number)
    parsed = Integer(issue_number.to_s.strip, 10)
    raise ArgumentError, "Issue number must be positive: #{issue_number}" unless parsed.positive?

    parsed
  rescue ArgumentError
    raise ArgumentError, "Invalid issue number: #{issue_number}"
  end

  private def transition_status!(feedback_id:, note:, remove:, status:, update:)
    params = FeedbackRecordBuilder.build_transition(
      feedback_id:, now: clock.call.utc, remove:, status:, update: update.merge(note:)
    )
    store.update_item(**params)
  end
end
