# frozen_string_literal: true

require 'base64'
require 'time'
require_relative '../lib/llm/errors'
require_relative '../lib/llm/resolver'
require_relative 'schema'

# Stores parent-configured BYOK API keys encrypted with AWS KMS using
# `encryption_context: { 'account_id' => account_id }`.
class ByokKey
  class InvalidProviderError < ArgumentError; end
  class InvalidKeyError < ArgumentError; end

  PROVIDERS = %w[gemini openai anthropic].freeze

  attr_accessor :clock, :store

  def self.mask_hint(raw_key)
    cleaned = raw_key.to_s.strip
    tail = cleaned.length >= 4 ? cleaned[-4, 4] : cleaned
    "...#{tail}"
  end

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  # Verifies credentials with a live `ping!`, encrypts `api_key` with KMS, and
  # persists ciphertext plus a masked 4-character `key_hint`.
  # Raises `InvalidProviderError` or `InvalidKeyError` on invalid input or
  # failed verification.
  def save!(account_id:, api_key:, provider:, model_override: nil, transport: nil)
    cleaned_provider = validate_provider!(provider)
    cleaned_key = validate_api_key!(api_key)
    cleaned_model = clean_model_override(model_override)

    verify_credentials!(cleaned_provider, cleaned_key, cleaned_model, transport)
    ciphertext = encrypt_key(account_id, cleaned_key)
    record = build_record(account_id, ciphertext, cleaned_key, cleaned_model, cleaned_provider)
    store.put_item(record)
    safe_status(record)
  end

  def status(account_id)
    item = fetch_item(account_id)
    item ? safe_status(item) : nil
  end

  # Decrypts and returns `{ api_key:, model_override:, provider: }`, or `nil`
  # when no BYOK key is saved for `account_id`.
  def decrypt_for(account_id)
    item = fetch_item(account_id)
    return nil unless item

    response = store.kms.decrypt(
      ciphertext_blob: Base64.strict_decode64(item.fetch('ciphertext_blob')),
      encryption_context: { 'account_id' => account_id }
    )
    { api_key: response.plaintext, model_override: item['model_override'],
      provider: item.fetch('provider') }
  end

  def delete!(account_id)
    store.delete_item(partition_key: Schema.student_pk(account_id), sort_key: Schema.byok_sk)
    nil
  end

  private def fetch_item(account_id)
    store.get_item(
      consistent_read: true,
      partition_key: Schema.student_pk(account_id),
      sort_key: Schema.byok_sk
    )
  end

  private def validate_provider!(provider)
    cleaned = provider.to_s.strip.downcase
    return cleaned if PROVIDERS.include?(cleaned)

    raise InvalidProviderError, "Unsupported AI provider: #{provider}"
  end

  private def validate_api_key!(api_key)
    cleaned = api_key.to_s.strip
    raise InvalidKeyError, 'Please enter an API key.' if cleaned.empty? || cleaned == 'REPLACE_ME'

    cleaned
  end

  private def clean_model_override(model_override)
    trimmed = model_override.to_s.strip
    trimmed.empty? ? nil : trimmed
  end

  private def verify_credentials!(provider, api_key, model_override, transport)
    adapter = LLM::Resolver.build_adapter(provider:, api_key:, model: model_override, transport:)
    adapter.ping!
  rescue LLM::Error => e
    raise InvalidKeyError, "Could not verify that API key: #{e.message}"
  end

  private def encrypt_key(account_id, raw_key)
    response = store.kms.encrypt(
      encryption_context: { 'account_id' => account_id },
      key_id: store.kms_key_id,
      plaintext: raw_key
    )
    Base64.strict_encode64(response.ciphertext_blob)
  end

  private def build_record(account_id, ciphertext_blob, raw_key, model_override, provider)
    record = {
      Schema::PK => Schema.student_pk(account_id),
      Schema::SK => Schema.byok_sk,
      'ciphertext_blob' => ciphertext_blob,
      'key_hint' => self.class.mask_hint(raw_key),
      'provider' => provider,
      'verified_at' => clock.call.utc.iso8601
    }
    record['model_override'] = model_override if model_override
    record
  end

  private def safe_status(item)
    {
      key_hint: item['key_hint'],
      model_override: item['model_override'],
      provider: item['provider'],
      verified_at: item['verified_at']
    }
  end
end
