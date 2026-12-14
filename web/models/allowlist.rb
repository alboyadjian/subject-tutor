# frozen_string_literal: true

require 'openssl'
require 'time'
require_relative '../lib/config'
require_relative '../models/schema'

# Manages HMAC-SHA256 email and Google Workspace domain allowlist digests
# stored under `PK = META, SK = ALLOWLIST`.
class Allowlist
  EMAIL_PATTERN = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/
  DOMAIN_PATTERN = /\A\*@([^@\s]+\.[^@\s]+)\z/

  attr_accessor :store

  class << self
    def digest(raw_text, secret: Config.email_hmac_secret)
      normalized = raw_text.to_s.strip.downcase
      OpenSSL::HMAC.hexdigest('SHA256', secret, normalized)
    end

    # Parses one allowlist line, stripping `#` comments and whitespace.
    # Raises `ArgumentError` for malformed lines.
    #
    # Examples:
    #   Allowlist.parse_entry('student@school.org # year 7')
    #   # => [:email, 'student@school.org']
    #   Allowlist.parse_entry('*@school.org')
    #   # => [:domain, 'school.org']
    #   Allowlist.parse_entry('# comment only')
    #   # => nil
    def parse_entry(raw_line)
      cleaned = raw_line.to_s.split('#', 2).first.to_s.strip.downcase
      return nil if cleaned.empty?

      domain_match = cleaned.match(DOMAIN_PATTERN)
      return [:domain, domain_match[1]] if domain_match
      return [:email, cleaned] if cleaned.match?(EMAIL_PATTERN)

      raise ArgumentError, "Invalid allowlist entry: #{raw_line.inspect}"
    end
  end

  def initialize(store:)
    self.store = store
  end

  def fetch
    stored = store.get_item(
      consistent_read: true,
      partition_key: Schema.meta_pk,
      sort_key: Schema.allowlist_sk
    ) || {}

    {
      domain_hmacs: Array(stored['domain_hmacs']),
      email_hmacs: Array(stored['email_hmacs']),
      updated_at: stored['updated_at']
    }
  end

  # Returns true only when `email_verified` is `true` and either the exact
  # email digest or a matching `hosted_domain` digest is allowlisted.
  def permitted?(email:, email_verified:, hosted_domain: nil)
    return false unless email_verified == true

    normalized_email = email.to_s.strip.downcase
    email_domain = normalized_email.split('@', 2)[1].to_s
    return false if email_domain.empty?

    current = fetch
    return true if current[:email_hmacs].include?(self.class.digest(normalized_email))

    domain_match?(current[:domain_hmacs], email_domain, hosted_domain)
  end

  def add(entry_text)
    kind, normalized = self.class.parse_entry(entry_text)
    raise ArgumentError, 'Blank allowlist entry' unless kind

    current = fetch
    target = kind == :domain ? current[:domain_hmacs] : current[:email_hmacs]
    target << self.class.digest(normalized)
    persist(domain_hmacs: current[:domain_hmacs], email_hmacs: current[:email_hmacs])
  end

  def remove(entry_text)
    kind, normalized = self.class.parse_entry(entry_text)
    raise ArgumentError, 'Blank allowlist entry' unless kind

    current = fetch
    digest_value = self.class.digest(normalized)
    target = kind == :domain ? current[:domain_hmacs] : current[:email_hmacs]
    target.delete(digest_value)
    persist(domain_hmacs: current[:domain_hmacs], email_hmacs: current[:email_hmacs])
  end

  def sync_entries(raw_lines)
    buckets = { domain: [], email: [] }
    Array(raw_lines).each do |line|
      kind, normalized = self.class.parse_entry(line)
      buckets[kind] << self.class.digest(normalized) if kind
    end

    persist(domain_hmacs: buckets[:domain], email_hmacs: buckets[:email])
  end

  def summary
    current = fetch
    {
      domain_count: current[:domain_hmacs].size,
      domain_prefixes: current[:domain_hmacs].map { |digest| digest[0, 8] },
      email_count: current[:email_hmacs].size,
      email_prefixes: current[:email_hmacs].map { |digest| digest[0, 8] },
      updated_at: current[:updated_at]
    }
  end

  private def domain_match?(domain_hmacs, email_domain, hosted_domain)
    normalized_hd = hosted_domain.to_s.strip.downcase
    return false if normalized_hd.empty? || normalized_hd != email_domain

    domain_hmacs.include?(self.class.digest(email_domain))
  end

  private def persist(domain_hmacs:, email_hmacs:)
    now = Time.now.utc.iso8601
    store.put_item(
      'PK' => Schema.meta_pk,
      'SK' => Schema.allowlist_sk,
      'domain_hmacs' => domain_hmacs.uniq.sort,
      'email_hmacs' => email_hmacs.uniq.sort,
      'updated_at' => now
    )
    summary
  end
end
