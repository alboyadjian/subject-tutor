# frozen_string_literal: true

require 'time'
require_relative '../lib/ulid'
require_relative 'schema'

class Subject
  class ValidationError < ArgumentError; end

  DOMAINS = %w[humanities maths].freeze

  attr_accessor :clock, :store

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def list(_account_id = nil, group_id: 'default')
    store.query(
      expression_attribute_values: { ':pk' => Schema.study_group_pk(group_id),
                                     ':prefix' => 'SUBJECT#' },
      key_condition_expression: 'PK = :pk AND begins_with(SK, :prefix)'
    )
  end

  def find(_account_id, subject_id, group_id: 'default')
    store.get_item(
      consistent_read: true,
      partition_key: Schema.study_group_pk(group_id),
      sort_key: Schema.subject_sk(subject_id)
    )
  end

  def create!(domain:, title:, account_id: nil, group_id: 'default')
    _ = account_id
    cleaned_domain, cleaned_title = validate_subject!(domain, title)
    subject_id = "sub_#{Ulid.generate(time: clock.call.utc)}"
    record = build_record(group_id, cleaned_domain, cleaned_title, subject_id)
    store.put_item(record)
    record
  end

  private def validate_subject!(domain, title)
    cleaned_title = title.to_s.strip
    cleaned_domain = domain.to_s.strip.downcase
    raise ValidationError, 'Subject title is required.' if cleaned_title.empty?
    unless DOMAINS.include?(cleaned_domain)
      raise ValidationError, "Unsupported subject domain: #{domain}"
    end

    [cleaned_domain, cleaned_title]
  end

  private def build_record(group_id, domain, title, subject_id)
    {
      Schema::PK => Schema.study_group_pk(group_id),
      Schema::SK => Schema.subject_sk(subject_id),
      'created_at' => clock.call.utc.iso8601,
      'domain' => domain,
      'subject_id' => subject_id,
      'title' => title
    }
  end
end
