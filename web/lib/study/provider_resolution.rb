# frozen_string_literal: true

require_relative '../llm/resolver'

module Study
  # Picks the LLM provider for a study turn. Including classes set `@store` and
  # `@transport`, and may set `@llm_provider` to bypass the resolver in tests.
  module ProviderResolution
    private def resolve_provider(account_id)
      @llm_provider || LLM::Resolver.for_student(
        account_id, operation: :study_turn, store: @store, transport: @transport
      )
    end
  end
end
