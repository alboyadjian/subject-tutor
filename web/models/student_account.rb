# frozen_string_literal: true

require 'time'
require_relative 'allowlist'
require_relative 'schema'

class StudentAccount
  attr_accessor :store

  class << self
    def derive_initials(family_name: nil, full_name: nil, given_name: nil)
      first = ascii_initial(given_name)
      last = ascii_initial(family_name)
      return "#{first}#{last}" if first && last

      tokens = full_name.to_s.strip.split(/\s+/)
      token_initials = [ascii_initial(tokens.first), ascii_initial(tokens.last)].compact
      return token_initials.join if token_initials.size == 2

      'ST'
    end

    def format_tag(initials, sequence_number)
      sequence_number <= 1 ? initials : "#{initials}#{sequence_number}"
    end

    private def ascii_initial(raw_text)
      ascii = raw_text.to_s.unicode_normalize(:nfkd).gsub(/[^\x00-\x7F]/, '')
      match = ascii.match(/[A-Za-z]/)
      match ? match[0].upcase : nil
    end
  end

  def initialize(store:)
    self.store = store
  end

  def provision!(account_id:, email:, family_name: nil, full_name: nil, given_name: nil)
    now = Time.now.utc.iso8601
    existing = find_profile(account_id)
    return refresh_existing(account_id, email, existing, now) if existing

    initials = self.class.derive_initials(family_name:, full_name:, given_name:)
    student_tag = self.class.format_tag(initials, increment_initials_counter(initials))
    write_new_account(account_id:, email:, now:, student_tag:)
    { 'account_id' => account_id, 'student_tag' => student_tag }
  end

  private def find_profile(account_id)
    store.get_item(
      consistent_read: true,
      partition_key: Schema.student_pk(account_id),
      sort_key: Schema.profile_sk
    )
  end

  private def refresh_existing(account_id, email, existing, now)
    store.update_item(
      expression_attribute_values: { ':now' => now },
      key: { Schema::PK => Schema.student_pk(account_id), Schema::SK => Schema.profile_sk },
      update_expression: 'SET last_login_at = :now'
    )
    ensure_email_lookup(account_id, email, existing['created_at'] || now)
    { 'account_id' => account_id, 'student_tag' => existing['student_tag'] }
  end

  private def increment_initials_counter(initials)
    response = store.update_item(
      expression_attribute_names: { '#counter' => 'count' },
      expression_attribute_values: { ':one' => 1 },
      key: { Schema::PK => Schema.meta_pk, Schema::SK => Schema.initials_sk(initials) },
      return_values: 'UPDATED_NEW',
      update_expression: 'ADD #counter :one'
    )
    response.attributes['count'].to_i
  end

  private def write_new_account(account_id:, email:, now:, student_tag:)
    store.put_item(
      'PK' => Schema.student_pk(account_id),
      'SK' => Schema.profile_sk,
      'created_at' => now,
      'last_login_at' => now,
      'student_tag' => student_tag
    )
    ensure_email_lookup(account_id, email, now)
  end

  private def ensure_email_lookup(account_id, email, now)
    email_hmac = Allowlist.digest(email)
    store.put_item(
      'PK' => Schema.email_hmac_pk(email_hmac),
      'SK' => Schema.account_sk,
      'account_id' => account_id,
      'created_at' => now
    )
  end
end
