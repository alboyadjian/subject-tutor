# frozen_string_literal: true

require 'aws-sdk-lambda'
require 'json'
require_relative '../config'

module Jobs
  # Enqueues background work across three execution backends:
  # - `:inline` runs synchronously in the caller thread (tests and `bin/dev`)
  # - `:puma_thread` spawns a background Ruby thread
  # - `:lambda_self` invokes this Lambda asynchronously via `Event`, handled by
  #   `SubjectTutor::AwsHandler.process`
  class Runner
    BACKENDS = %i[inline puma_thread lambda_self].freeze

    # Executes a serialized job event dispatched by `job_type`.
    #
    # Currently maps `"ingest_module"` to `Ingestion::Pipeline#run!` and raises
    # `ArgumentError` for any other `job_type`.
    def self.execute_event(event, store: nil, transport: nil)
      require_relative '../ingestion/pipeline'
      job_type = read_field(event, 'job_type').to_s
      payload = read_field(event, 'payload') || {}
      raise ArgumentError, "Unknown job_type: #{job_type}" unless job_type == 'ingest_module'

      Ingestion::Pipeline.new(store: store || Store.new, transport:).run!(
        account_id: read_field(payload, 'account_id'),
        module_id: read_field(payload, 'module_id')
      )
    end

    def self.read_field(hash, key)
      hash[key] || hash[key.to_sym]
    end

    def initialize(backend: nil, lambda_client: nil, store: nil, transport: nil)
      @backend = (backend || Config.jobs_runner).to_sym
      unless BACKENDS.include?(@backend)
        raise ArgumentError,
              "Unsupported jobs backend: #{@backend}"
      end

      @lambda_client = lambda_client
      @store = store
      @transport = transport
    end

    # Enqueues `job_type` with `payload` on the configured backend.
    def enqueue(job_type:, payload:)
      event = { 'job_type' => job_type.to_s, 'payload' => payload }
      case @backend
      when :inline
        self.class.execute_event(event, store: @store, transport: @transport)
      when :puma_thread
        Thread.new { self.class.execute_event(event, store: @store, transport: @transport) }
      when :lambda_self
        invoke_lambda_async(event)
      end
    end

    private def invoke_lambda_async(event)
      client = @lambda_client || Aws::Lambda::Client.new(Config.aws_client_options)
      fn_name = ENV.fetch('AWS_LAMBDA_FUNCTION_NAME', 'subject-tutor-dev')
      client.invoke(function_name: fn_name, invocation_type: 'Event', payload: JSON.generate(event))
    end
  end
end

module SubjectTutor
  Jobs = ::Jobs
end
