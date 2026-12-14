# frozen_string_literal: true

module Study
  # Raised when a study action doesn't match the active turn, such as answering a
  # turn that is already graded. Routes return HTTP 409 for it.
  class ConflictError < StandardError; end
end
