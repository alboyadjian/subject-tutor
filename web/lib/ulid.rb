# frozen_string_literal: true

require 'securerandom'

module Ulid
  ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'
  RANDOM_CHARS = 16
  TIME_CHARS = 10

  class << self
    def generate(time: Time.now.utc)
      timestamp_ms = (time.to_f * 1000).to_i
      random_int = SecureRandom.random_bytes(10).unpack1('H*').to_i(16)
      "#{encode(timestamp_ms, TIME_CHARS)}#{encode(random_int, RANDOM_CHARS)}"
    end

    private def encode(value, length)
      chars = Array.new(length, ALPHABET[0])
      remainder = value
      (length - 1).downto(0) do |index|
        chars[index] = ALPHABET[remainder & 0x1F]
        remainder >>= 5
      end
      chars.join
    end
  end
end
