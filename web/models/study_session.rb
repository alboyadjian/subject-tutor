# frozen_string_literal: true

require 'time'
require_relative 'schema'

class StudySession
  attr_accessor :clock, :store

  def initialize(store:, clock: -> { Time.now.utc })
    self.clock = clock
    self.store = store
  end

  def find(module_id)
    store.get_item(
      consistent_read: true,
      partition_key: Schema.module_pk(module_id),
      sort_key: Schema.active_turn_sk
    )
  end

  def save!(module_id, state)
    record = state.merge(
      Schema::PK => Schema.module_pk(module_id),
      Schema::SK => Schema.active_turn_sk,
      'module_id' => module_id,
      'updated_at' => clock.call.utc.iso8601
    )
    store.put_item(record)
    record
  end

  def clear!(module_id)
    store.delete_item(
      partition_key: Schema.module_pk(module_id),
      sort_key: Schema.active_turn_sk
    )
  end
end
