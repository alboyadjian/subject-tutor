# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Store do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:table_name) { 'subject-tutor-test' }
  let(:store) { described_class.new(dynamodb: dynamodb_client, table_name:) }
  let(:student_pk) { 'STUDENT#google_123' }
  let(:profile_sk) { 'PROFILE' }

  describe '#put_item' do
    it 'rejects plaintext email without calling DynamoDB' do
      expect do
        store.put_item('PK' => student_pk, 'SK' => profile_sk, 'email' => 'a@example.org')
      end.to raise_error(Schema::PlaintextPIIError)
    end

    it 'rejects plaintext name without calling DynamoDB' do
      expect do
        store.put_item('PK' => student_pk, 'SK' => profile_sk, 'name' => 'Student A')
      end.to raise_error(Schema::PlaintextPIIError)
    end

    it 'rejects plaintext display_name without calling DynamoDB' do
      expect do
        store.put_item('PK' => student_pk, 'SK' => profile_sk, 'display_name' => 'Student A')
      end.to raise_error(Schema::PlaintextPIIError)
    end

    it 'rejects plaintext given_name and family_name without calling DynamoDB' do
      expect do
        store.put_item('PK' => student_pk, 'SK' => profile_sk, 'given_name' => 'Student')
      end.to raise_error(Schema::PlaintextPIIError)
    end

    it 'rejects nested camelCase displayName without calling DynamoDB' do
      expect do
        store.put_item('PK' => 'MODULE#1', 'SK' => 'META', 'meta' => { displayName: 'Student A' })
      end.to raise_error(Schema::PlaintextPIIError)
    end

    it 'forwards valid zero-PII items to DynamoDB' do
      item_attributes = {
        'PK' => student_pk,
        'SK' => profile_sk,
        'created_at' => '2026-12-13T00:00:00Z',
        'student_tag' => 'AB'
      }

      store.put_item(item_attributes)

      expect(dynamodb_client).to have_received(:put_item).with(
        item: item_attributes,
        table_name:
      )
    end
  end

  describe '#batch_write_items' do
    it 'rejects batches containing a plaintext PII key' do
      batch = [
        { 'PK' => student_pk, 'SK' => profile_sk, 'student_tag' => 'AB' },
        { 'PK' => 'STUDENT#google_456', 'SK' => profile_sk, 'email' => 'student@example.org' }
      ]

      expect { store.batch_write_items(batch) }.to raise_error(Schema::PlaintextPIIError)
    end
  end

  describe '#update_item' do
    it 'rejects PII attributes mapped through expression_attribute_names' do
      expect do
        store.update_item(
          expression_attribute_names: { '#n' => 'display_name' },
          expression_attribute_values: { ':v' => 'Student A' },
          key: { 'PK' => student_pk, 'SK' => profile_sk },
          update_expression: 'SET #n = :v'
        )
      end.to raise_error(Schema::PlaintextPIIError)
    end

    it 'rejects PII attributes written directly in update_expression' do
      expect do
        store.update_item(
          expression_attribute_values: { ':v' => 'student@example.org' },
          key: { 'PK' => student_pk, 'SK' => profile_sk },
          update_expression: 'SET email = :v'
        )
      end.to raise_error(Schema::PlaintextPIIError)
    end
  end
end
