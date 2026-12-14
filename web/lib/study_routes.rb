# frozen_string_literal: true

require_relative 'markdown'
require_relative 'module_helpers'
require_relative 'study_action_helpers'
require_relative 'study_route_support'
require_relative 'study_view_helpers'

# Turn Card routes for the Diagnostic and Gap-filling phases. Each request goes
# to the service for the module's current stage.
module StudyRoutes
  def self.registered(app)
    app.helpers ModuleHelpers
    app.helpers StudyRouteSupport
    app.helpers StudyViewHelpers
    app.helpers Helpers
    app.helpers StudyActionHelpers
    register_routes(app)
  end

  def self.register_routes(app)
    app.get('/modules/:id/study') { handle_study_show }
    app.post('/modules/:id/study/respond') { handle_study_respond }
    app.post('/modules/:id/study/continue') { handle_study_continue }
    app.post('/modules/:id/study/hint') { handle_study_hint }
    app.post('/modules/:id/study/acknowledge') { handle_study_acknowledge }
  end

  module Helpers
    def handle_study_show
      require_signed_in!
      @mod = load_owned_module!(params['id'])
      service = study_service(@mod)
      @session = service&.current_or_start!(mod: @mod, account_id: current_account_id)
      return redirect("/modules/#{@mod['module_id']}") unless @session

      @turn = @session['current_turn']
      @page_title = "#{@mod['title']} — #{StudyRouteSupport::PHASE_TITLES[@mod['stage']]}"
      erb :'study/turn_card', layout: :layout
    rescue LLM::RateLimitError, UsageLimiter::QuotaExceededError => e
      handle_study_rate_limit(e, html_only: true)
    end

    def handle_study_respond
      require_signed_in!
      mod = load_owned_module!(params['id'])
      res = study_service!(mod).submit_answer!(mod:, account_id: current_account_id,
                                               **respond_payload)
      render_respond_success(mod, res[:evaluation])
    rescue Study::ConflictError => e
      json_or_redirect_error(409, mod, e.message)
    rescue LLM::RateLimitError, UsageLimiter::QuotaExceededError => e
      handle_study_rate_limit(e)
    end

    def handle_study_continue
      require_signed_in!
      mod = load_owned_module!(params['id'])
      res = study_service!(mod).continue!(mod:, account_id: current_account_id)
      redirect_url = continue_redirect_url(mod, res[:finished])
      return json_response(finished: res[:finished], ok: true, redirect_url:) if json_request?

      redirect redirect_url
    rescue Study::ConflictError => e
      json_or_redirect_error(409, mod, e.message)
    rescue LLM::RateLimitError, UsageLimiter::QuotaExceededError => e
      handle_study_rate_limit(e)
    end

    private def respond_payload
      data = json_request? ? parse_json_payload : params
      {
        not_sure: data['not_sure'] == true || data['not_sure'].to_s == 'true',
        student_answer: data['student_answer'].to_s,
        student_working: data['student_working'].to_s
      }
    end

    private def render_respond_success(mod, evaluation)
      return redirect(study_path(mod)) unless json_request?

      json_response(
        continue_url: "#{study_path(mod)}/continue",
        evaluation: evaluation.merge(
          'tutor_feedback_html' => Markdown.render(evaluation['tutor_feedback'])
        ),
        ok: true
      )
    end
  end
end
