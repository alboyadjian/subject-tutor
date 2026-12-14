# frozen_string_literal: true

require_relative '../models/allowlist'
require_relative '../models/schema'

class FeedbackRateLimiter
  class ExceededError < StandardError; end

  HOURLY_LIMIT = 10
  TTL_SECONDS = 2 * 60 * 60

  def initialize(store:)
    @store = store
  end

  def check!(account_id:, client_ip:, now:)
    response = increment_counter(bucket_key(account_id:, client_ip:), now)
    return unless response.attributes['count'].to_i > HOURLY_LIMIT

    raise ExceededError, 'Too many feedback reports right now. Please try again later.'
  end

  private def increment_counter(key_bucket, now)
    @store.update_item(
      expression_attribute_names: { '#counter' => 'count' },
      expression_attribute_values: { ':one' => 1, ':ttl' => now.to_i + TTL_SECONDS },
      key: { Schema::PK => Schema.meta_pk,
             Schema::SK => Schema.feedback_rate_limit_sk(key_bucket, now.strftime('%Y%m%d%H')) },
      return_values: 'UPDATED_NEW',
      update_expression: 'ADD #counter :one SET ttl_epoch = if_not_exists(ttl_epoch, :ttl)'
    )
  end

  private def bucket_key(account_id:, client_ip:)
    cleaned = account_id.to_s.strip
    return "ACCOUNT##{cleaned}" unless cleaned.empty? || cleaned == 'anonymous'

    normalized_ip = client_ip.to_s.strip
    "IP_HMAC##{Allowlist.digest(normalized_ip.empty? ? 'unknown' : normalized_ip)}"
  end
end
