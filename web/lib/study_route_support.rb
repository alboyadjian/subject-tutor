# frozen_string_literal: true

require_relative 'markdown'
require_relative 'study/diagnostic'
require_relative 'study/gap_filling'

# Shared plumbing for the study routes: picking the phase service, JSON
# responses, and error handling.
module StudyRouteSupport
  STUDY_SERVICES = { 'diagnostic' => Study::Diagnostic, 'gap_filling' => Study::GapFilling }.freeze
  PHASE_TITLES = { 'diagnostic' => 'Diagnostic', 'gap_filling' => 'Gap-filling' }.freeze

  # Returns the service for the module's current stage, or nil when the stage
  # has no Turn Card.
  private def study_service(mod)
    STUDY_SERVICES[mod['stage']]&.new(store: app_store, transport: settings.llm_transport)
  end

  # Returns the service for `mod`, raising `Study::ConflictError` when its stage
  # has no Turn Card.
  private def study_service!(mod)
    study_service(mod) || raise(Study::ConflictError, 'This module has no active study step.')
  end

  private def study_path(mod) = "/modules/#{mod['module_id']}/study"

  private def continue_redirect_url(mod, finished)
    finished ? "/modules/#{mod['module_id']}" : study_path(mod)
  end

  private def json_response(payload)
    content_type :json
    JSON.generate(payload)
  end

  private def json_or_redirect_error(code, mod, message)
    return json_halt(code, error: message, ok: false) if json_request?

    redirect study_path(mod)
  end

  private def handle_study_rate_limit(err, html_only: false)
    @quota_message = err.message
    return json_halt(429, error: err.message, ok: false) if !html_only && json_request?

    status 429
    erb :quota_exceeded, layout: :layout
  end
end
