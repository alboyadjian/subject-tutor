# frozen_string_literal: true

require 'spec_helper'
require_relative '../../lib/ulid'

RSpec.describe Ulid do
  describe '.generate' do
    it 'produces a 26-character Crockford Base32 identifier' do
      ulid = described_class.generate

      expect(ulid).to match(/\A[0-9A-HJKMNP-TV-Z]{26}\z/)
    end

    it 'orders ULIDs lexicographically by timestamp' do
      earlier = described_class.generate(time: Time.utc(2026, 12, 13, 10, 0, 0))
      later = described_class.generate(time: Time.utc(2026, 12, 13, 10, 0, 5))

      expect(earlier < later).to be(true)
    end
  end
end
