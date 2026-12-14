# frozen_string_literal: true

module LLM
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
      usage_limiter.consume!(
        account_id:,
        ingestions: operation == :ingestion ? 1 : 0,
        study_turns: operation == :study_turn ? 1 : 0
      )
      response = yield
      usage_limiter.record_tokens!(account_id:, tokens: response.usage[:total_tokens])
      response
    end
  end
end
