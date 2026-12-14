# frozen_string_literal: true

require_relative 'ingestion/source_note_sanitizer'

module ModuleActionHelpers
  def handle_presign_upload
    require_signed_in!
    mod = load_owned_module!(params['id'])
    payload = parse_json_payload
    result = create_presigned_upload(mod, payload)
    content_type :json
    JSON.generate(material: result[:material], ok: true, upload_url: result[:upload_url])
  rescue Material::FrozenError => e
    json_halt 409, error: e.message, ok: false
  rescue Material::ValidationError => e
    json_halt 400, error: e.message, ok: false
  end

  def create_presigned_upload(mod, payload)
    Material.new(store: app_store).create_upload!(
      mod:, filename: payload['filename'], mime_type: payload['mime_type'],
      byte_size: payload['byte_size']
    )
  end

  def handle_mark_uploaded
    require_signed_in!
    mod = load_owned_module!(params['id'])
    if LearningModule.frozen_materials?(mod)
      json_halt(409, error: 'Materials are frozen.', ok: false)
    end

    Material.new(store: app_store).mark_uploaded!(mod['module_id'], params['material_id'])
    json_ok
  end

  def handle_add_note
    require_signed_in!
    mod = load_owned_module!(params['id'])
    create_note_for(mod)
    redirect "/modules/#{mod['module_id']}"
  rescue Material::FrozenError => e
    halt 409, error_body(409, e.message)
  rescue Material::ValidationError => e
    render_note_error(mod, e.message)
  end

  def create_note_for(mod)
    Material.new(store: app_store).create_note!(
      mod:, title: params['title'], content: params['content']
    )
  end

  def render_note_error(mod, message)
    @mod = mod
    @materials = Material.new(store: app_store).list(mod['module_id'])
    render_validation_error(:'modules/show', message)
  end

  def handle_start_ingest
    require_signed_in!
    mod = load_owned_module!(params['id'])
    halt 409, error_body(409, 'Module is already frozen.') if LearningModule.frozen_materials?(mod)

    LearningModule.new(store: app_store).update_stage!(mod['module_id'], 'ingesting')
    enqueue_ingest_job(mod['module_id'])
    redirect "/modules/#{mod['module_id']}"
  end

  def enqueue_ingest_job(module_id)
    Jobs::Runner.new(
      backend: settings.jobs_backend, store: app_store, transport: settings.llm_transport
    ).enqueue(job_type: :ingest_module, payload: { account_id: current_account_id, module_id: })
  end

  def handle_map_show
    require_signed_in!
    @mod = load_owned_module!(params['id'])
    @concept_map = ConceptMap.new(store: app_store).find(@mod['module_id'])
    redirect "/modules/#{@mod['module_id']}" unless @concept_map

    assign_map_view_state(@mod)
    @page_title = "Concept Map: #{@mod['title']} — Subject Tutor"
    erb :'modules/map', layout: :layout
  end

  def handle_start_diagnostic
    require_signed_in!
    mod = load_owned_module!(params['id'])
    freeze_and_start!(mod, Array(params['core_ids']))
    redirect "/modules/#{mod['module_id']}"
  rescue ConceptMap::FrozenError => e
    halt 409, error_body(409, e.message)
  rescue ConceptMap::ValidationError => e
    render_map_error(mod, e.message)
  end

  def freeze_and_start!(mod, core_ids)
    frozen_map = ConceptMap.new(store: app_store).freeze_and_update_tiers!(
      mod['module_id'], core_ids:
    )
    Mastery.new(store: app_store).initialize_for_map!(mod['module_id'], frozen_map)
    LearningModule.new(store: app_store).update_stage!(mod['module_id'], 'diagnostic')
  end

  def render_map_error(mod, message)
    @mod = mod
    @concept_map = ConceptMap.new(store: app_store).find(mod['module_id'])
    assign_map_view_state(mod)
    render_validation_error(:'modules/map', message)
  end

  def assign_map_view_state(mod)
    @material_filenames = Ingestion::SourceNoteSanitizer.filenames_for_map(
      store: app_store, module_id: mod['module_id'], concept_map: @concept_map
    )
    @nodes_by_id = (@concept_map['nodes'] || []).to_h { |n| [n['concept_id'], n] }
  end
end
