# frozen_string_literal: true

require 'optparse'

module FeedbackCliOptions
  VALUE_FLAGS = %w[env status title summary route reason note].freeze
  LOCAL_ENV = {
    'AWS_ACCESS_KEY_ID' => 'test',
    'AWS_ENDPOINT_URL' => 'http://127.0.0.1:4566',
    'AWS_REGION' => 'us-east-1',
    'AWS_SECRET_ACCESS_KEY' => 'test'
  }.freeze

  class << self
    def parse!(raw_args, options)
      env_name = 'dev'
      OptionParser.new do |opts|
        register_boolean_flags(opts, options)
        VALUE_FLAGS.each do |flag|
          opts.on("--#{flag} VALUE") { |val| env_name = assign(options, flag, val, env_name) }
        end
        opts.on('--limit N', Integer) { |val| options[:limit] = val }
        opts.on('--issue N', Integer) { |val| options[:issue] = val }
      end.parse!(raw_args)
      env_name
    end

    def configure_environment!(local:, env_name:)
      ENV['RACK_ENV'] = local ? 'development' : ENV.fetch('RACK_ENV', 'production')
      defaults = { 'AWS_REGION' => 'us-east-1', 'APP_TABLE' => "subject-tutor-#{env_name}" }
      defaults.merge!(LOCAL_ENV) if local
      defaults.each { |key, value| ENV[key] ||= value }
    end

    private def register_boolean_flags(opts, options)
      %w[local dry-run json].each do |flag|
        opts.on("--#{flag}") { options[flag.tr('-', '_').to_sym] = true }
      end
    end

    private def assign(options, flag, value, current_env)
      return value if flag == 'env'

      options[flag.to_sym] = value
      current_env
    end
  end
end
