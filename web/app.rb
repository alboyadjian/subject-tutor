# frozen_string_literal: true

require 'erb'
require 'json'
require 'rack/session/cookie'
require 'securerandom'
require 'sinatra/base'

require_relative 'lib/auth_helpers'
require_relative 'lib/config'
require_relative 'lib/feedback_routes'
require_relative 'lib/jobs/runner'
require_relative 'lib/llm'
require_relative 'lib/markdown'
require_relative 'lib/module_routes'
require_relative 'lib/oauth'
require_relative 'lib/settings_routes'
require_relative 'lib/study_routes'
require_relative 'lib/usage_limiter'
require_relative 'models/allowlist'
require_relative 'models/attempt'
require_relative 'models/byok_key'
require_relative 'models/concept_map'
require_relative 'models/feedback_report'
require_relative 'models/learning_module'
require_relative 'models/mastery'
require_relative 'models/material'
require_relative 'models/privacy_contract'
require_relative 'models/schema'
require_relative 'models/store'
require_relative 'models/study_session'
require_relative 'models/subject'
require_relative 'services/dev_students'
require_relative 'services/secrets'

class App < Sinatra::Base
  configure do
    set :jobs_backend, nil
    set :llm_transport, nil
    set :method_override, true
    set :oauth_client, nil
    set :public_folder, File.join(__dir__, 'public')
    set :raise_errors, false
    set :root, __dir__
    set :show_exceptions, false
    set :static, true
    set :store, nil
    set :views, File.join(__dir__, 'views')
  end

  use Rack::Session::Cookie,
      expire_after: 14 * 24 * 60 * 60,
      httponly: true,
      key: 'subject_tutor.session',
      same_site: :lax,
      secret: Config.session_secret,
      secure: !Config.local_mode? && !Config.test?

  helpers AuthHelpers
  register FeedbackRoutes
  register ModuleRoutes
  register SettingsRoutes
  register StudyRoutes

  before do
    next unless %w[POST PUT PATCH DELETE].include?(request.request_method) && !valid_csrf_token?

    json_halt(403, error: 'Invalid CSRF token.', ok: false) if json_request?
    halt 403, erb(:access_denied, layout: :layout, locals: { reason: 'Invalid CSRF token.' })
  end

  before '/dev/*' do
    DevStudents.assert_local_bypass_safe!
  rescue DevStudents::UnsafeBypassError
    halt 403, erb(:access_denied, layout: :layout, locals: { reason: 'Dev login is disabled.' })
  end

  get '/health' do
    content_type :json
    JSON.generate(local: Config.local_mode?, ok: true, version: Config.app_version)
  end

  get '/privacy' do
    @page_title = 'Privacy Policy — Subject Tutor'
    erb :privacy, layout: :layout
  end

  get '/login' do
    redirect '/dev/login' if Config.local_mode? && !Config.oauth_configured?
    @page_title = 'Sign In — Subject Tutor'
    erb :login, layout: :layout
  end

  get '/auth/google' do
    state = SecureRandom.hex(24)
    session['oauth_state'] = state
    redirect oauth_client.authorize_url(state:)
  end

  get '/api/oauth/callback' do
    return halt 400, erb(:access_denied, layout: :layout) if params['error']
    return halt 400, erb(:access_denied, layout: :layout) unless valid_oauth_state?

    identity = oauth_client.authenticate!(code: params['code'])
    return halt 403, erb(:access_denied, layout: :layout) unless allowlist_permits?(identity)

    provisioned = provision_student(identity)
    sign_in_session!(
      account_id: provisioned['account_id'],
      display_name: identity[:display_name],
      student_tag: provisioned['student_tag']
    )
    redirect '/'
  end

  get '/logout' do
    session.clear
    redirect '/login'
  end

  post '/logout' do
    session.clear
    redirect '/login'
  end

  get '/dev/login' do
    @page_title = 'Local Dev Sign In — Subject Tutor'
    @students = DevStudents.all
    erb :dev_login, layout: :layout
  end

  post '/dev/login' do
    student = DevStudents.find(params['student_id'])
    halt 400, 'Unknown dev student' unless student

    provisioned = provision_student(student)
    sign_in_session!(
      account_id: provisioned['account_id'],
      display_name: student[:display_name],
      student_tag: provisioned['student_tag']
    )
    redirect '/'
  end

  get '/' do
    if signed_in?
      load_dashboard_state
      return erb(:dashboard, layout: :layout)
    end
    @page_title = 'Subject Tutor'
    erb :home, layout: :layout
  end
end
