# frozen_string_literal: true

require 'open3'

class FeedbackPromoter
  class CommandError < StandardError; end

  UUID_SEGMENT = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
  ULID_SEGMENT = /\A[0-9A-HJKMNP-TV-Z]{26}\z/
  PREFIXED_ID_SEGMENT = /\A(?:mod|mat|fb|sub)_[A-Za-z0-9_-]+\z/i
  HEX_OR_NUMERIC_SEGMENT = /\A(?:\d+|[0-9a-f]{16,})\z/i

  def initialize(issue_creator: nil)
    @issue_creator = issue_creator || method(:default_issue_creator)
  end

  def build_body(item:, summary:, route: nil)
    context = item['screenContext'] || {}
    app_version = context['appVersion'] || 'unknown'
    route_pattern = anonymize_route(route || context['path'])

    <<~MARKDOWN
      ## Problem Summary

      #{summary.strip}

      ## Context

      - **Feedback ID:** `#{item['feedbackId']}` (inspect privately with `web/bin/feedback show #{item['feedbackId']}`)
      - **Route pattern:** `#{route_pattern}`
      - **App version:** `#{app_version}`
    MARKDOWN
  end

  def create_issue!(body:, title:)
    @issue_creator.call(body:, title:)
  end

  def anonymize_route(raw_path)
    trimmed = raw_path.to_s.strip
    return 'unknown (screen context omitted)' if trimmed.empty?

    segments = trimmed.split('/', -1).map do |segment|
      next segment if segment.empty?

      id_like_segment?(segment) ? ':id' : segment
    end
    segments.join('/')
  end

  def format_list_row(item)
    path = item.dig('screenContext', 'path') || '-'
    preview = item['message'].to_s.gsub(/\s+/, ' ')[0, 72]
    "#{item['feedbackId']} | #{item['createdAt']} | #{item['studentTag']} | #{path} | #{preview}"
  end

  def format_report_lines(item)
    lines = [
      "Feedback ID: #{item['feedbackId']}", "Status:      #{item['status']}",
      "Created:     #{item['createdAt']}", "Message:\n#{item['message']}",
      "Student:     #{item['studentTag']} (#{item['accountId']})"
    ]
    append_triage_lines(lines, item)
    ctx = item['screenContext']
    lines << (ctx ? "Screen context:\n#{JSON.pretty_generate(ctx)}" : 'Screen context: (omitted)')
  end

  private def append_triage_lines(lines, item)
    { 'triagedAt' => 'Triaged At:  ', 'githubIssueNumber' => 'GitHub Issue:#',
      'dismissReason' => 'Reason:      ', 'triageNote' => 'Note:        ' }.each do |k, label|
      lines << "#{label}#{item[k]}" if item[k]
    end
  end

  private def id_like_segment?(segment)
    [UUID_SEGMENT, ULID_SEGMENT, PREFIXED_ID_SEGMENT, HEX_OR_NUMERIC_SEGMENT].any? do |pattern|
      segment.match?(pattern)
    end
  end

  private def default_issue_creator(body:, title:)
    stdout, stderr, status = Open3.capture3(
      'gh', 'issue', 'create', '--title', title, '--body', body
    )
    raise CommandError, "gh issue create failed: #{stderr.strip}" unless status.success?

    match = stdout.match(%r{/issues/(\d+)})
    raise CommandError, "Could not parse issue number from gh output: #{stdout.strip}" unless match

    match[1].to_i
  end
end
