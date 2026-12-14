# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/jobs/runner'

RSpec.describe Jobs::Runner do
  describe '#enqueue' do
    it 'invokes AWS Lambda asynchronously when backend is :lambda_self' do
      lambda_client = instance_spy(Aws::Lambda::Client)
      runner = described_class.new(backend: :lambda_self, lambda_client:)

      runner.enqueue(job_type: :ingest_module, payload: { account_id: 'g1', module_id: 'm1' })

      expect(lambda_client).to have_received(:invoke).with(
        hash_including(invocation_type: 'Event',
                       payload: JSON.generate(job_type: 'ingest_module',
                                              payload: { account_id: 'g1', module_id: 'm1' }))
      )
    end

    it 'dispatches :inline jobs to Ingestion::Pipeline' do
      pipeline = instance_spy(Ingestion::Pipeline)
      allow(Ingestion::Pipeline).to receive(:new).and_return(pipeline)
      runner = described_class.new(backend: :inline, store: instance_double(Store))

      runner.enqueue(job_type: :ingest_module, payload: { account_id: 'g1', module_id: 'm1' })

      expect(pipeline).to have_received(:run!).with(account_id: 'g1', module_id: 'm1')
    end
  end
end
