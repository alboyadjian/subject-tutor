# frozen_string_literal: true

require 'time'
require_relative '../models/concept_map'
require_relative '../models/learning_module'
require_relative '../models/schema'
require_relative 'shared_material_copier'

# Lists shared Study group modules and forks one into a student's own
# personal `LearningModule` with isolated S3 copies and an unfrozen Concept map.
class SharedModuleForker
  def self.dashboard_state(store:, account_id:, group_id: 'default')
    subjects = Array(Subject.new(store:).list(account_id, group_id:))
    mods = Array(LearningModule.new(store:).list_for_student(account_id))
    shared = available_for_student(store:, owned_modules: mods, group_id:)
    { modules_by_subject: mods.group_by { |m| m['subject_id'] },
      shared_modules_by_subject: shared.group_by { |m| m['subject_id'] }, subjects: }
  end

  # Returns shared modules in `group_id` that the student does not already own
  # or have a personal fork for.
  def self.available_for_student(store:, owned_modules:, group_id: 'default')
    shared = Array(store.query(
                     expression_attribute_values: { ':gsi2pk' => Schema.study_group_pk(group_id) },
                     index_name: Schema::GSI2_NAME,
                     key_condition_expression: 'GSI2PK = :gsi2pk',
                     scan_index_forward: false
                   ))
    joined_ids = Array(owned_modules).flat_map do |mod|
      [mod['module_id'], mod['source_module_id']]
    end.compact
    shared.reject { |mod| joined_ids.include?(mod['module_id']) }
  end

  def initialize(store:, clock: -> { Time.now.utc })
    @store = store
    @clock = clock
  end

  # Idempotently creates a personal copy of `source_module_id` for `account_id`,
  # copying Materials and any Concept map (`0` LLM tokens).
  def join!(account_id:, source_module_id:)
    source = find_shared!(source_module_id)
    return source if source['owner_account_id'] == account_id

    existing = find_existing_fork(account_id, source['module_id'])
    return existing if existing

    fork_module!(account_id, source)
  end

  private def find_shared!(module_id)
    item = @store.get_item(consistent_read: true, partition_key: Schema.module_pk(module_id),
                           sort_key: Schema.module_meta_sk)
    raise LearningModule::NotFoundError, "Learning module not found: #{module_id}" unless item
    return item if item['shared'] == true

    raise LearningModule::ForbiddenError, 'This learning module is not shared.'
  end

  private def find_existing_fork(account_id, source_module_id)
    Array(LearningModule.new(store: @store).list_for_student(account_id)).find do |mod|
      mod['source_module_id'] == source_module_id
    end
  end

  private def fork_module!(account_id, source)
    new_mod = create_personal_module!(account_id, source)
    source_map = ConceptMap.new(store: @store).find(source['module_id'])
    SharedMaterialCopier.new(store: @store).copy_all!(
      source_module_id: source['module_id'], new_mod:, has_map: !source_map.nil?
    )
    source_map ? activate_forked_map!(new_mod, source_map) : new_mod
  end

  private def activate_forked_map!(new_mod, source_map)
    ConceptMap.new(store: @store, clock: @clock).save!(new_mod['module_id'], source_map)
    LearningModule.new(store: @store, clock: @clock).update_stage!(
      new_mod['module_id'], 'reviewing_map'
    )
    new_mod.merge('stage' => 'reviewing_map')
  end

  private def create_personal_module!(account_id, source)
    subject = { 'domain' => source['domain'], 'subject_id' => source['subject_id'] }
    LearningModule.new(store: @store, clock: @clock).create!(
      account_id:, shared: false, source_module_id: source['module_id'],
      subject:, title: source['title']
    )
  end
end
