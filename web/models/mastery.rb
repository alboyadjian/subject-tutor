# frozen_string_literal: true

require 'time'
require_relative 'schema'

class Mastery
  STATES = %w[unassessed gap practising ready secure].freeze

  attr_accessor :clock, :store

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def list(module_id)
    store.query(
      expression_attribute_values: { ':pk' => Schema.module_pk(module_id),
                                     ':prefix' => 'MASTERY#' },
      key_condition_expression: 'PK = :pk AND begins_with(SK, :prefix)'
    )
  end

  def initialize_for_map!(module_id, concept_map)
    now = clock.call.utc.iso8601
    records = Array(concept_map['nodes']).map { |node| build_mastery(module_id, node, now) }
    store.batch_write_items(records) unless records.empty?
    records
  end

  private def build_mastery(module_id, node, now)
    concept_id = node['concept_id'].to_s
    {
      Schema::PK => Schema.module_pk(module_id),
      Schema::SK => Schema.mastery_sk(concept_id),
      'attempt_count' => 0,
      'concept_id' => concept_id,
      'state' => 'unassessed',
      'tier' => node['tier'],
      'updated_at' => now
    }
  end
end
