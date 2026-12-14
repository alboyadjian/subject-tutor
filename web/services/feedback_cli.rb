# frozen_string_literal: true

require 'json'
require_relative '../lib/config'
require_relative '../models/feedback_report'
require_relative '../models/store'
require_relative 'feedback_cli_options'
require_relative 'feedback_promoter'

class FeedbackCli
  attr_accessor :argv, :env_name, :io, :options, :promoter, :store

  def initialize(argv:, io: $stdout, issue_creator: nil, store: nil)
    self.argv = argv.dup
    self.env_name = 'dev'
    self.io = io
    self.options = { dry_run: false, json: false, local: false, status: 'unaddressed' }
    self.promoter = FeedbackPromoter.new(issue_creator:)
    self.store = store
  end

  def run
    self.env_name = FeedbackCliOptions.parse!(argv, options)
    FeedbackCliOptions.configure_environment!(local: options[:local], env_name:) unless store
    dispatch(argv)
  rescue ArgumentError, FeedbackPromoter::CommandError, FeedbackReport::NotFoundError,
         OptionParser::InvalidOption, OptionParser::MissingArgument => e
    io.puts("Error: #{e.message}")
    1
  end

  private def report_repo
    @report_repo ||= FeedbackReport.new(store: self.store ||= Store.new)
  end

  private def dispatch(args)
    case args.first
    when 'list' then run_list
    when 'show' then run_show(args[1])
    when 'promote' then run_promote(args[1])
    when 'resolve' then run_resolve(args[1])
    when 'dismiss' then run_dismiss(args[1])
    else
      io.puts('Usage: bin/feedback [--local] [--env ENV] <list|show|promote|resolve|dismiss> ...')
      1
    end
  end

  private def run_list
    items = report_repo.list(limit: options[:limit], status: options[:status])
    return 0 if print_json_if_requested?(items)

    print_list_items(items)
    0
  end

  private def print_list_items(items)
    return io.puts("No #{options[:status]} feedback reports.") if items.empty?

    items.each { |item| io.puts(promoter.format_list_row(item)) }
  end

  private def run_show(feedback_id)
    item = report_repo.find!(require_arg(feedback_id, 'feedback_id'))
    return 0 if print_json_if_requested?(item)

    io.puts(promoter.format_report_lines(item).join("\n"))
    0
  end

  private def run_promote(feedback_id)
    id, title, body = prepare_promotion(feedback_id)
    return 0 if print_dry_run_promote?(title, body)

    issue_number = promoter.create_issue!(body:, title:)
    report_repo.resolve!(id, issue_number:, note: options[:note])
    io.puts("Promoted #{id} -> GitHub issue ##{issue_number} (status=triaged)")
    0
  end

  private def prepare_promotion(feedback_id)
    id = require_arg(feedback_id, 'feedback_id')
    title = require_arg(options[:title], '--title')
    summary = require_arg(options[:summary], '--summary')
    body = promoter.build_body(item: report_repo.find!(id), route: options[:route], summary:)
    [id, title, body]
  end

  private def print_dry_run_promote?(title, body)
    return false unless options[:dry_run]

    io.puts("Dry-run issue title: #{title}\n\n#{body}")
    true
  end

  private def run_resolve(feedback_id)
    id = require_arg(feedback_id, 'feedback_id')
    issue_number = require_arg(options[:issue], '--issue')
    report_repo.resolve!(id, issue_number:, note: options[:note])
    io.puts("Resolved #{id} -> GitHub issue ##{issue_number} (status=triaged)")
    0
  end

  private def run_dismiss(feedback_id)
    id = require_arg(feedback_id, 'feedback_id')
    reason = require_arg(options[:reason], '--reason')
    report_repo.dismiss!(id, reason:, note: options[:note])
    io.puts("Dismissed #{id} (reason=#{reason}, status=dismissed)")
    0
  end

  private def print_json_if_requested?(data)
    return false unless options[:json]

    io.puts(JSON.pretty_generate(data))
    true
  end

  private def require_arg(value, label)
    raise ArgumentError, "Missing required #{label}" if value.to_s.strip.empty?

    value
  end
end
