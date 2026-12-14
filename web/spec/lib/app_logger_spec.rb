# frozen_string_literal: true

require 'json'
require 'spec_helper'
require 'stringio'
require_relative '../../lib/app_logger'

RSpec.describe AppLogger do
  it 'writes single-line JSON and redacts API key and Bearer token shapes' do
    buffer = StringIO.new
    described_class.error(
      'llm_http_error',
      detail: 'Invalid key AIzaSyAbCdEf1234567890 and Bearer tok_abc123',
      io: buffer,
      status: 400
    )
    parsed = JSON.parse(buffer.string)

    expect([parsed['level'], parsed['event'], parsed['status'],
            parsed['detail'].include?('AIzaSy'), parsed['detail'].include?('[REDACTED]')]).to eq(
              ['error', 'llm_http_error', 400, false, true]
            )
  end

  it 'rejects forbidden PII keys via PiiGuard' do
    buffer = StringIO.new

    expect do
      described_class.info('bad_log', email: 'student@school.org', io: buffer)
    end.to raise_error(PiiGuard::PlaintextPIIError)
  end
end
