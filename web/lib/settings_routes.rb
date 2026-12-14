# frozen_string_literal: true

module SettingsRoutes
  module Helpers
    def require_signed_in!
      return if signed_in?
      return json_halt(401, error: 'Please sign in first.', ok: false) if json_request?

      redirect '/login'
    end

    def load_settings_state
      limiter = UsageLimiter.new(store: app_store)
      @byok_status = ByokKey.new(store: app_store).status(current_account_id)
      @usage = limiter.current_usage(account_id: current_account_id)
      @student_limits = limiter.student_limits
      @page_title = 'Settings — Subject Tutor'
    end

    def handle_settings_show
      require_signed_in!
      load_settings_state
      @flash_notice = settings_flash_notice
      erb :settings, layout: :layout
    end

    def settings_flash_notice
      return 'Your parent BYOK key was verified and saved.' if params['saved'] == '1'
      return 'Your BYOK key was removed. Using the shared tutor again.' if params['removed'] == '1'

      nil
    end

    def handle_byok_save
      require_signed_in!
      save_byok_key!
      redirect '/settings?saved=1'
    rescue ByokKey::InvalidProviderError, ByokKey::InvalidKeyError => e
      render_byok_error(e.message)
    end

    def save_byok_key!
      ByokKey.new(store: app_store).save!(
        account_id: current_account_id, api_key: params['api_key'], provider: params['provider'],
        model_override: params['model_override'], transport: settings.llm_transport
      )
    end

    def render_byok_error(message)
      load_settings_state
      @flash_error = message
      status 422
      erb :settings, layout: :layout
    end

    def handle_byok_delete
      require_signed_in!
      ByokKey.new(store: app_store).delete!(current_account_id)
      return json_ok if json_request?

      redirect '/settings?removed=1'
    end

    def json_ok
      content_type :json
      JSON.generate(ok: true)
    end
  end

  def self.registered(app)
    app.helpers Helpers
    app.get('/settings') { handle_settings_show }
    app.post('/settings/byok') { handle_byok_save }
    app.delete('/settings/byok') { handle_byok_delete }
    register_quota_handler(app)
  end

  def self.register_quota_handler(app)
    app.error UsageLimiter::QuotaExceededError do |err|
      return json_halt(429, error: err.message, ok: false, quota_exceeded: true) if json_request?

      status 429
      @page_title = 'Daily Limit Reached — Subject Tutor'
      @quota_message = err.message
      erb :quota_exceeded, layout: :layout
    end
  end
end
