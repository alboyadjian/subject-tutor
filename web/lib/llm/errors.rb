# frozen_string_literal: true

module LLM
  class Error < StandardError; end
  class AuthenticationError < Error; end
  class RateLimitError < Error; end
  class RequestError < Error; end
  class InvalidResponseError < Error; end

  Response = Data.define(:text, :data, :usage, :model, :provider)
end
