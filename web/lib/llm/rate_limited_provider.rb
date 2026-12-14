# frozen_string_literal: true

module LLM
  # Wraps an LLM provider with pre-flight quota checks (`UsageLimiter#check!`)
  # and post-success accounting (`UsageLimiter#record!`) across three
  # operations:
  # - `:study_turn` checks and records 1 study turn plus response tokens
  # - `:extraction` checks `ingestions: 1` pre-flight and records response tokens
  # - `:ingestion` checks `ingestions: 1` pre-flight and records `ingestions: 1`
  #   plus response tokens
  class RateLimitedProvider
    attr_reader :account_id, :operation, :provider, :usage_limiter

    def initialize(account_id:, operation:, provider:, usage_limiter:)
      @account_id = account_id
      @operation = operation
      @provider = provider
      @usage_limiter = usage_limiter
    end

    def default_model = provider.default_model
    def model = provider.model
    def provider_name = provider.provider_name
    def ping! = provider.ping!

    def complete_text(system:, messages:, attachments: [], max_tokens: 1024, thinking_level: nil)
      run_with_quota do
        provider.complete_text(system:, messages:, attachments:, max_tokens:, thinking_level:)
      end
    end

    def complete_json(system:, messages:, schema:, attachments: [], **)
      run_with_quota do
        provider.complete_json(system:, messages:, schema:, attachments:, **)
      end
    end

    private def run_with_quota
      usage_limiter.check!(account_id:, **check_deltas)
      response = yield
      usage_limiter.record!(account_id:, **record_deltas(response))
      response
    end

    private def check_deltas
      ingestion_op? ? { ingestions: 1, study_turns: 0 } : { ingestions: 0, study_turns: 1 }
    end

    private def record_deltas(response)
      {
        estimated_tokens: response.usage[:total_tokens].to_i,
        ingestions: operation.to_sym == :ingestion ? 1 : 0,
        study_turns: operation.to_sym == :study_turn ? 1 : 0
      }
    end

    private def ingestion_op?
      %i[extraction ingestion].include?(operation.to_sym)
    end
  end
end
