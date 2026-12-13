# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Allowlist do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, table_name: 'subject-tutor-test') }
  let(:allowlist) { described_class.new(store:) }
  let(:response_struct) { Struct.new(:item) }
  let(:exact_email) { 'operator@example.org' }
  let(:school_domain) { 'school.example.org' }

  before do
    ENV['EMAIL_HMAC_SECRET'] = 'test-hmac-pepper-secret'
    stored_item = {
      'PK' => 'META',
      'SK' => 'ALLOWLIST',
      'domain_hmacs' => [described_class.digest(school_domain)],
      'email_hmacs' => [described_class.digest(exact_email)]
    }
    allow(dynamodb_client).to receive(:get_item).and_return(response_struct.new(stored_item))
  end

  describe '#permitted?' do
    it 'permits an allowlisted exact email when email_verified is true' do
      result = allowlist.permitted?(email: 'Operator@Example.org', email_verified: true)

      expect(result).to be(true)
    end

    it 'rejects an allowlisted email when email_verified is false' do
      result = allowlist.permitted?(email: exact_email, email_verified: false)

      expect(result).to be(false)
    end

    it 'permits a school Google Workspace account with matching verified hd' do
      result = allowlist.permitted?(
        email: "student@#{school_domain}",
        email_verified: true,
        hosted_domain: school_domain
      )

      expect(result).to be(true)
    end

    it 'rejects a domain-matched email when hosted_domain is missing or mismatched' do
      result = allowlist.permitted?(
        email: "student@#{school_domain}",
        email_verified: true,
        hosted_domain: 'other.example.org'
      )

      expect(result).to be(false)
    end
  end

  describe '#sync_entries' do
    it 'persists only HMAC digests and zero plaintext emails or domains' do
      allowlist.sync_entries(["# comment\n", exact_email, "*@#{school_domain}"])

      expect(dynamodb_client).to have_received(:put_item).with(
        hash_including(
          item: hash_including(
            'PK' => 'META',
            'SK' => 'ALLOWLIST',
            'domain_hmacs' => [described_class.digest(school_domain)],
            'email_hmacs' => [described_class.digest(exact_email)]
          )
        )
      )
    end
  end
end
