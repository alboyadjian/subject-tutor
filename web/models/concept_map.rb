# frozen_string_literal: true

require 'time'
require_relative 'schema'

# Stores a Learning module's `CONCEPT_MAP#v<n>` item and enforces immutability
# once `diagnostic` begins.
class ConceptMap
  class FrozenError < StandardError; end
  class ValidationError < ArgumentError; end

  attr_accessor :clock, :store

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def find(module_id, version = 'v1')
    store.get_item(
      consistent_read: true,
      partition_key: Schema.module_pk(module_id),
      sort_key: Schema.concept_map_sk(version)
    )
  end

  # Saves an unfrozen Concept map. Raises `FrozenError` if the map is frozen.
  def save!(module_id, payload, version: 'v1')
    existing = find(module_id, version)
    raise FrozenError, 'Concept map is frozen and cannot be overwritten.' if existing&.dig('frozen')

    record = build_map_record(module_id, payload, version)
    store.put_item(record)
    record
  end

  # Updates node tiers from `core_ids` and freezes the Concept map.
  # Raises `ValidationError` when `core_ids` is empty or the map is missing, and
  # `FrozenError` if already frozen.
  def freeze_and_update_tiers!(module_id, core_ids:, version: 'v1')
    map, selected = validate_unfrozen_map!(module_id, version, core_ids)
    frozen_record = map.merge('frozen' => true, 'frozen_at' => clock.call.utc.iso8601,
                              'nodes' => apply_tiers(map['nodes'], selected))
    store.put_item(frozen_record)
    frozen_record
  end

  private def validate_unfrozen_map!(module_id, version, core_ids)
    map = find(module_id, version)
    raise ValidationError, 'Concept map not found.' unless map
    raise FrozenError, 'Concept map is already frozen.' if map['frozen']

    selected = Array(core_ids).map(&:to_s)
    raise ValidationError, 'Select at least one core concept before starting.' if selected.empty?

    [map, selected]
  end

  private def build_map_record(module_id, payload, version)
    {
      Schema::PK => Schema.module_pk(module_id), Schema::SK => Schema.concept_map_sk(version),
      'created_at' => clock.call.utc.iso8601, 'edges' => payload_array(payload, 'edges'),
      'frozen' => false, 'nodes' => payload_array(payload, 'nodes'),
      'source_notes' => payload_array(payload, 'source_notes'), 'version' => version,
      'worksheet_problems' => payload_array(payload, 'worksheet_problems')
    }
  end

  private def payload_array(payload, key)
    Array(payload[key] || payload[key.to_sym])
  end

  private def apply_tiers(nodes, selected)
    nodes.map do |node|
      tier = selected.include?(node['concept_id'].to_s) ? 'core' : 'enrichment'
      node.merge('tier' => tier)
    end
  end
end
