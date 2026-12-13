# frozen_string_literal: true

ENV['RACK_ENV'] = 'test'
ENV['SESSION_SECRET'] ||= 'test-session-secret-must-be-at-least-64-bytes-long-for-rack-hmac!!'

require 'base64'
require 'cgi'
require 'json'
require 'rack/test'

require_relative '../app'

RSpec.configure do |config|
  config.include Rack::Test::Methods

  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  def app
    App
  end
end
