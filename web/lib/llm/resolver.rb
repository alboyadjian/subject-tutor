# frozen_string_literal: true

require_relative '../config'
require_relative '../usage_limiter'
require_relative '../../models/byok_key'
require_relative 'anthropic_adapter'
require_relative 'errors'
require_relative 'gemini_adapter'
require_relative 'openai_adapter'
require_relative 'rate_limited_provider'

module LLM
  # Selects the LLM provider for a student and operation (`:study_turn`,
  # `:extraction`, or `:ingestion`).
  module Resolver
    ADAPTERS = {
      'anthropic' => AnthropicAdapter,
      'gemini' => GeminiAdapter,
      'openai' => OpenAIAdapter
    }.freeze

    class << self
      # Instantiates an unthrottled adapter for `provider`, raising `ArgumentError`
      # for unknown provider names.
      def build_adapter(provider:, api_key:, model: nil, transport: nil)
        adapter_class = ADAPTERS[provider.to_s.strip.downcase]
        raise ArgumentError, "Unknown LLM provider: #{provider}" unless adapter_class

        adapter_class.new(api_key:, model:, transport:)
      end

      # Returns an unthrottled BYOK adapter when the student has one saved, or
      # the shared `GeminiAdapter` wrapped in `RateLimitedProvider`.
      #
      # Uses `GeminiAdapter::INGESTION_MODEL` when `operation` is `:extraction`
      # or `:ingestion` unless a BYOK `model_override` is set.
      def for_student(
        account_id, operation: :study_turn, store: Store.new, transport: nil, usage_limiter: nil
      )
        byok = ByokKey.new(store:).decrypt_for(account_id)
        return build_byok_adapter(byok, operation, transport) if byok

        RateLimitedProvider.new(
          account_id:, operation:,
          provider: GeminiAdapter.new(
            api_key: Config.gemini_api_key, model: gemini_model_for(operation), transport:
          ),
          usage_limiter: usage_limiter || UsageLimiter.new(store:)
        )
      end

      private def build_byok_adapter(byok, operation, transport)
        model = byok[:model_override].to_s.strip
        if model.empty? && byok[:provider].to_s.strip.downcase == 'gemini'
          model = gemini_model_for(operation)
        end
        build_adapter(provider: byok[:provider], api_key: byok[:api_key], model:, transport:)
      end

      private def gemini_model_for(operation)
        if %i[extraction ingestion].include?(operation.to_sym)
          GeminiAdapter::INGESTION_MODEL
        else
          GeminiAdapter::DEFAULT_MODEL
        end
      end
    end
  end
end
