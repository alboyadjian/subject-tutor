# frozen_string_literal: true

require_relative 'ingestion/source_note_sanitizer'
require_relative 'ingestion/unit_checkpoint'
require_relative '../services/shared_module_forker'

module ModuleHelpers
  STAGE_LABELS = { 'capstone' => 'Capstone', 'complete' => 'Complete', 'diagnostic' => 'Diagnostic',
                   'draft' => 'Draft', 'enrichment' => 'Enrichment', 'gap_filling' => 'Gap-filling',
                   'ingest_failed' => 'Needs retry', 'ingesting' => 'Preparing…',
                   'reviewing_map' => 'Review Concept map' }.freeze

  def stage_label(stage) = STAGE_LABELS.fetch(stage.to_s, stage.to_s)
  def material_status_label(mat) = Ingestion::UnitCheckpoint.status_badge(mat)

  def format_source_note(note)
    Ingestion::SourceNoteSanitizer.replace_material_ids(note, @material_filenames)
  end

  def load_dashboard_state
    state = SharedModuleForker.dashboard_state(store: app_store, account_id: current_account_id)
    @subjects, @modules_by_subject, @shared_modules_by_subject = state.values_at(
      :subjects, :modules_by_subject, :shared_modules_by_subject
    )
    @page_title = 'Dashboard — Subject Tutor'
  end

  def load_owned_module!(module_id)
    LearningModule.new(store: app_store).find_owned!(module_id, account_id: current_account_id)
  rescue LearningModule::NotFoundError => e
    halt(404, error_body(404, e.message))
  rescue LearningModule::ForbiddenError => e
    halt(403, error_body(403, e.message))
  end

  def error_body(code, message)
    return JSON.generate(error: message, ok: false) if json_request?

    @error_title = code == 403 ? 'Access denied' : 'Not found'
    @error_message = message
    erb :error, layout: :layout
  end

  def handle_subject_create
    require_signed_in!
    Subject.new(store: app_store).create!(account_id: current_account_id, domain: params['domain'],
                                          title: params['title'])
    redirect '/'
  rescue Subject::ValidationError => e
    load_dashboard_state
    render_validation_error(:dashboard, e.message)
  end

  def handle_module_new
    require_signed_in!
    @subjects = Subject.new(store: app_store).list(current_account_id)
    @selected_subject_id = params['subject_id']
    @page_title = 'New Learning Module — Subject Tutor'
    erb :'modules/new', layout: :layout
  end

  def handle_module_create
    require_signed_in!
    subject = Subject.new(store: app_store).find(current_account_id, params['subject_id'])
    halt 422, 'Unknown subject' unless subject

    mod = create_module_record!(subject)
    redirect "/modules/#{mod['module_id']}"
  rescue LearningModule::ValidationError => e
    render_module_new_error(e.message)
  end

  def render_module_new_error(message)
    @subjects = Subject.new(store: app_store).list(current_account_id)
    render_validation_error(:'modules/new', message)
  end

  def create_module_record!(subject)
    LearningModule.new(store: app_store).create!(
      account_id: current_account_id, subject:, title: params['title']
    )
  end

  def handle_module_show
    require_signed_in!
    @mod = load_owned_module!(params['id'])
    @materials = Material.new(store: app_store).list(@mod['module_id'])
    @page_title = "#{@mod['title']} — Subject Tutor"
    render_stage_view(@mod)
  end

  def render_stage_view(mod)
    case mod['stage']
    when 'ingesting' then erb(:'modules/ingesting', layout: :layout)
    when 'reviewing_map' then redirect("/modules/#{mod['module_id']}/map")
    when 'diagnostic', 'gap_filling' then redirect("/modules/#{mod['module_id']}/study")
    when 'draft', 'ingest_failed' then erb(:'modules/show', layout: :layout)
    else erb(:'modules/active', layout: :layout)
    end
  end

  def render_validation_error(template, message)
    status 422
    @flash_error = message
    erb template, layout: :layout
  end

  def handle_module_status
    require_signed_in!
    mod = load_owned_module!(params['id'])
    content_type :json
    mats = mod['stage'] == 'ingesting' ? Material.new(store: app_store).list(mod['module_id']) : nil
    progress_label = mats ? Ingestion::UnitCheckpoint.progress_label(mats) : nil
    JSON.generate(ingest_error: mod['ingest_error'], module_id: mod['module_id'],
                  progress_label:, redirect_url: stage_redirect_url(mod), stage: mod['stage'])
  end

  def stage_redirect_url(mod)
    base = "/modules/#{mod['module_id']}"
    return "#{base}/map" if mod['stage'] == 'reviewing_map'
    return "#{base}/study" if %w[diagnostic gap_filling].include?(mod['stage'])

    base
  end
end
