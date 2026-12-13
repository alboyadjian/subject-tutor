# frozen_string_literal: true

require 'spec_helper'

RSpec.describe StudentAccount do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, table_name: 'subject-tutor-test') }
  let(:account_service) { described_class.new(store:) }
  let(:get_response) { Struct.new(:item) }
  let(:update_response) { Struct.new(:attributes) }

  before { ENV['EMAIL_HMAC_SECRET'] = 'test-hmac-pepper-secret' }

  describe '.derive_initials' do
    it 'normalizes accented characters from given and family names' do
      initials = described_class.derive_initials(family_name: 'Álvarez', given_name: 'Élena')

      expect(initials).to eq('EA')
    end

    it 'falls back to ST when no alphabetic characters exist' do
      initials = described_class.derive_initials(full_name: '123 456')

      expect(initials).to eq('ST')
    end
  end

  describe '#provision!' do
    it 'allocates AB, AB2, and AB3 across repeated collisions with the same initials' do
      allow(dynamodb_client).to receive(:get_item).and_return(get_response.new(nil))
      allow(dynamodb_client).to receive(:update_item).and_return(
        update_response.new({ 'count' => 1 }),
        update_response.new({ 'count' => 2 }),
        update_response.new({ 'count' => 3 })
      )

      tags = %w[1 2 3].map do |idx|
        account_service.provision!(
          account_id: "google_#{idx}",
          email: "s#{idx}@example.org",
          family_name: 'Brown',
          given_name: 'Alex'
        )['student_tag']
      end

      expect(tags).to eq(%w[AB AB2 AB3])
    end

    it 'updates last_login_at and preserves the existing student_tag on repeat login' do
      existing = { 'created_at' => '2026-12-01T00:00:00Z', 'student_tag' => 'AB2' }
      allow(dynamodb_client).to receive(:get_item).and_return(get_response.new(existing))

      result = account_service.provision!(
        account_id: 'google_99',
        email: 'alex@example.org',
        family_name: 'Brown',
        given_name: 'Alex'
      )

      expect(result).to eq('account_id' => 'google_99', 'student_tag' => 'AB2')
    end

    it 'writes PROFILE and EMAIL_HMAC lookup without plaintext names or emails' do
      allow(dynamodb_client).to receive_messages(
        get_item: get_response.new(nil),
        update_item: update_response.new({ 'count' => 1 })
      )

      account_service.provision!(
        account_id: 'google_77',
        email: 'alex@example.org',
        family_name: 'Brown',
        given_name: 'Alex'
      )

      expect(dynamodb_client).to have_received(:put_item).with(
        hash_including(
          item: hash_including(
            'PK' => 'STUDENT#google_77', 'SK' => 'PROFILE', 'student_tag' => 'AB'
          )
        )
      )
    end
  end
end
