# frozen_string_literal: true

require_relative 'markdown'
require_relative 'module_helpers'
require_relative 'study/diagnostic'

module StudyRoutes
  def self.registered(app)
    app.helpers ModuleHelpers
    app.helpers Helpers
    register_routes(app)
  end

  def self.register_routes(app)
    app.get('/modules/:id/study') { handle_study_show }
    app.post('/modules/:id/study/respond') { handle_study_respond }
    app.post('/modules/:id/study/continue') { handle_study_continue }
  end

  module Helpers
    def handle_study_show
      require_signed_in!
      @mod = load_owned_module!(params['id'])
      return redirect("/modules/#{@mod['module_id']}") unless @mod['stage'] == 'diagnostic'

      @session = diagnostic_service.current_or_start!(mod: @mod, account_id: current_account_id)
      @turn = @session['current_turn']
      @page_title = "#{@mod['title']} — Diagnostic"
      erb :'study/turn_card', layout: :layout
    rescue LLM::RateLimitError => e
      handle_study_rate_limit(e, html_only: true)
    end

    def handle_study_respond
      require_signed_in!
      mod = load_owned_module!(params['id'])
      payload = respond_payload
      res = diagnostic_service.submit_answer!(mod:, account_id: current_account_id, **payload)
      render_respond_success(mod, res[:evaluation])
    rescue Study::Diagnostic::ConflictError => e
      json_or_redirect_error(409, mod, e.message)
    rescue LLM::RateLimitError => e
      handle_study_rate_limit(e)
    end

    def handle_study_continue
      require_signed_in!
      mod = load_owned_module!(params['id'])
      res = diagnostic_service.continue!(mod:, account_id: current_account_id)
      redirect_url = continue_redirect_url(mod, res[:finished])
      return json_response(finished: res[:finished], ok: true, redirect_url:) if json_request?

      redirect redirect_url
    rescue Study::Diagnostic::ConflictError => e
      json_or_redirect_error(409, mod, e.message)
    rescue LLM::RateLimitError => e
      handle_study_rate_limit(e)
    end

    private def diagnostic_service
      Study::Diagnostic.new(store: app_store, transport: settings.llm_transport)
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
      return redirect("/modules/#{mod['module_id']}/study") unless json_request?

      json_response(
        continue_url: "/modules/#{mod['module_id']}/study/continue",
        evaluation: evaluation.merge(
          'tutor_feedback_html' => Markdown.render(evaluation['tutor_feedback'])
        ),
        ok: true
      )
    end

    private def continue_redirect_url(mod, finished)
      finished ? "/modules/#{mod['module_id']}" : "/modules/#{mod['module_id']}/study"
    end

    private def json_response(payload)
      content_type :json
      JSON.generate(payload)
    end

    private def json_or_redirect_error(code, mod, message)
      return json_halt(code, error: message, ok: false) if json_request?

      redirect "/modules/#{mod['module_id']}/study"
    end

    private def handle_study_rate_limit(err, html_only: false)
      @quota_message = err.message
      return json_halt(429, error: err.message, ok: false) if !html_only && json_request?

      status 429
      erb :quota_exceeded, layout: :layout
    end
  end
end
