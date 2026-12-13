# frozen_string_literal: true

require 'optparse'
require_relative '../lib/config'
require_relative '../models/allowlist'
require_relative '../models/store'
require_relative 'secrets'
require_relative 'student_eraser'

class AdminCli
  attr_accessor :argv, :env_name, :io, :options, :store

  def initialize(argv:, io: $stdout, store: nil)
    self.argv = argv.dup
    self.env_name = 'dev'
    self.io = io
    self.options = { dry_run: false, local: false }
    self.store = store
  end

  def run
    args = parse_flags!(argv)
    configure_environment! unless store
    dispatch(args)
  rescue ArgumentError, OptionParser::InvalidOption, StudentEraser::NotFoundError => e
    io.puts("Error: #{e.message}")
    1
  end

  private def parse_flags!(raw_args)
    parser = OptionParser.new do |opts|
      opts.on('--local') { options[:local] = true }
      opts.on('--dry-run') { options[:dry_run] = true }
      opts.on('--env ENV') { |value| self.env_name = value }
    end
    parser.parse!(raw_args)
    raw_args
  end

  private def configure_environment!
    if options[:local]
      apply_local_defaults
    else
      apply_remote_defaults
      Secrets.load!
    end
  end

  private def apply_local_defaults
    ENV['RACK_ENV'] = 'development'
    ENV['AWS_ENDPOINT_URL'] ||= 'http://127.0.0.1:4566'
    ENV['AWS_REGION'] ||= 'us-east-1'
    ENV['AWS_ACCESS_KEY_ID'] ||= 'test'
    ENV['AWS_SECRET_ACCESS_KEY'] ||= 'test'
    ENV['APP_TABLE'] ||= "subject-tutor-#{env_name}"
    ENV['MATERIALS_BUCKET'] ||= "subject-tutor-#{env_name}-materials"
  end

  private def apply_remote_defaults
    ENV['RACK_ENV'] ||= 'production'
    ENV['AWS_REGION'] ||= 'us-east-1'
    ENV['APP_TABLE'] ||= "subject-tutor-#{env_name}"
    ENV['MATERIALS_BUCKET'] ||= "subject-tutor-#{env_name}-materials"
    ENV['EMAIL_HMAC_SECRET_PARAM'] ||= "/subject-tutor/#{env_name}/email-hmac-secret"
  end

  private def active_store
    self.store ||= Store.new
  end

  private def dispatch(args)
    case args.first
    when 'allow' then run_allow(args[1..])
    when 'erase-student' then run_erase(args[1])
    else
      io.puts('Usage: bin/admin [--local] [--dry-run] [--env ENV] <allow|erase-student> ...')
      1
    end
  end

  private def run_allow(args)
    allowlist = Allowlist.new(store: active_store)
    case args.first
    when 'add' then print_summary('Added entry', allowlist.add(require_arg(args[1], 'entry')))
    when 'remove' then remove_allowlist_entry(allowlist, args[1])
    when 'list' then print_summary('Allowlist', allowlist.summary)
    when 'sync' then sync_allowlist(allowlist, require_arg(args[1], 'filepath'))
    else raise ArgumentError, 'Expected allow <add|remove|list|sync>'
    end
    0
  end

  private def remove_allowlist_entry(allowlist, raw_entry)
    print_summary('Removed entry', allowlist.remove(require_arg(raw_entry, 'entry')))
  end

  private def sync_allowlist(allowlist, filepath)
    raise ArgumentError, "File not found: #{filepath}" unless File.file?(filepath)

    summary = allowlist.sync_entries(File.readlines(filepath, chomp: true))
    print_summary("Synced #{filepath}", summary)
  end

  private def run_erase(identifier)
    target = require_arg(identifier, 'email|student_tag|account_id')
    summary = StudentEraser.new(store: active_store).erase!(target, dry_run: options[:dry_run])
    io.puts("Erase summary (dry_run=#{summary[:dry_run]}): account_id=#{summary[:account_id]} " \
            "dynamodb=#{summary[:deleted_dynamodb_count]} s3=#{summary[:deleted_s3_count]} " \
            "feedback=#{summary[:anonymized_feedback_count]}")
    0
  end

  private def require_arg(argument, label)
    raise ArgumentError, "Missing required #{label}" if argument.to_s.strip.empty?

    argument
  end

  private def print_summary(heading, summary)
    io.puts("#{heading}: emails=#{summary[:email_count]} " \
            "(#{summary[:email_prefixes].join(', ')}), " \
            "domains=#{summary[:domain_count]} (#{summary[:domain_prefixes].join(', ')})")
  end
end
