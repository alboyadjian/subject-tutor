# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Mastery do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: nil, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:repo) { described_class.new(store:) }

  describe '#update_substage!' do
    it 'sets substage, state and readiness_misses on MASTERY#<concept_id>' do
      repo.update_substage!('mod_1', 'c1', substage: 'practice', state: 'practising',
                                           readiness_misses: 1)

      expect(dynamodb_client).to have_received(:update_item).with(
        hash_including(
          expression_attribute_values: hash_including(':misses' => 1, ':st' => 'practising',
                                                      ':sub' => 'practice'),
          key: { 'PK' => 'MODULE#mod_1', 'SK' => 'MASTERY#c1' }
        )
      )
    end

    it 'rejects an unknown substage' do
      expect do
        repo.update_substage!('mod_1', 'c1', substage: 'review', state: 'practising',
                                             readiness_misses: 0)
      end.to raise_error(ArgumentError, /substage/)
    end
  end
end
