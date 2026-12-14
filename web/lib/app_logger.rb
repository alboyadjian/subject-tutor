# frozen_string_literal: true

require 'json'
require 'time'
require_relative 'config'
require_relative '../services/pii_guard'

# Emits single-line JSON logs to `$stderr` for CloudWatch Logs.
#
# Enforces `PiiGuard.check_payload!` on every event, redacts secret tokens in
# string fields, and stays silent on `$stderr` during RSpec runs.
module AppLogger
  SECRET_PATTERNS = [
    /AIza[0-9A-Za-z_-]{10,}/,
    /sk-(?:proj-|ant-)?[0-9A-Za-z_-]{10,}/,
    /Bearer\s+[0-9A-Za-z._-]+/i
  ].freeze

  class << self
    def info(event, io: $stderr, **fields)
      emit('info', event, io:, **fields)
    end

    def error(event, io: $stderr, **fields)
      emit('error', event, io:, **fields)
    end

    # Replaces Gemini, OpenAI/Anthropic, and Bearer token shapes with
    # `[REDACTED]`.
    #
    # Examples:
    #   AppLogger.redact('Key AIzaSyAbCdEf123456 failed')
    #   # => 'Key [REDACTED] failed'
    #   AppLogger.redact('Header Bearer tok_abc123')
    #   # => 'Header [REDACTED]'
    def redact(value)
      SECRET_PATTERNS.reduce(value.to_s) { |text, pattern| text.gsub(pattern, '[REDACTED]') }
    end

    private def emit(level, event, io:, **fields)
      payload = sanitize_fields(fields).merge(
        'event' => event.to_s, 'level' => level, 'ts' => Time.now.utc.iso8601(3)
      )
      PiiGuard.check_payload!(payload)
      return nil if (Config.test? || defined?(RSpec)) && io == $stderr

      io.puts(JSON.generate(payload))
    end

    private def sanitize_fields(fields)
      fields.transform_keys(&:to_s).transform_values do |val|
        val.is_a?(String) ? redact(val) : val
      end
    end
  end
end
