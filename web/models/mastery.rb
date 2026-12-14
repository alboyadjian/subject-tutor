# frozen_string_literal: true

require 'time'
require_relative 'schema'

# Stores each Concept map node's Mastery state under `MASTERY#<concept_id>`.
#
# During Gap-filling the item also carries `substage` and `readiness_misses`.
class Mastery
  STATES = %w[unassessed gap practising ready secure].freeze
  SUBSTAGES = %w[terminology worked_example practice readiness_check].freeze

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

  def update_concept!(module_id, concept_id, state:, rubric_rating:)
    raise ArgumentError, "Invalid mastery state: #{state}" unless STATES.include?(state.to_s)

    values = { ':inc' => 1, ':now' => clock.call.utc.iso8601,
               ':rating' => rubric_rating.to_f, ':st' => state.to_s }
    key = { Schema::PK => Schema.module_pk(module_id), Schema::SK => Schema.mastery_sk(concept_id) }
    store.update_item(
      expression_attribute_names: { '#st' => 'state' }, expression_attribute_values: values, key:,
      update_expression: 'SET #st = :st, latest_rating = :rating, updated_at = :now ' \
                         'ADD attempt_count :inc'
    )
  end

  # Records the Gap-filling substage a node has reached, without touching its
  # rating or attempt count. Raises `ArgumentError` for an unknown substage or state.
  def update_substage!(module_id, concept_id, substage:, state:, readiness_misses:)
    validate_substage!(substage, state)
    values = { ':misses' => readiness_misses.to_i, ':now' => clock.call.utc.iso8601,
               ':st' => state.to_s, ':sub' => substage.to_s }
    store.update_item(
      expression_attribute_names: { '#st' => 'state' }, expression_attribute_values: values,
      key: mastery_key(module_id, concept_id),
      update_expression: 'SET #st = :st, substage = :sub, readiness_misses = :misses, ' \
                         'updated_at = :now'
    )
  end

  private def validate_substage!(substage, state)
    raise ArgumentError, "Invalid substage: #{substage}" unless SUBSTAGES.include?(substage.to_s)
    raise ArgumentError, "Invalid mastery state: #{state}" unless STATES.include?(state.to_s)
  end

  private def mastery_key(module_id, concept_id)
    { Schema::PK => Schema.module_pk(module_id), Schema::SK => Schema.mastery_sk(concept_id) }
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
