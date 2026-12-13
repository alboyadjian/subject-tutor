# frozen_string_literal: true

require 'erb'
require 'json'
require 'rack/session/cookie'
require 'sinatra/base'

require_relative 'lib/config'
require_relative 'lib/markdown'
require_relative 'models/privacy_contract'
require_relative 'models/schema'
require_relative 'models/store'
require_relative 'services/secrets'

class App < Sinatra::Base
  configure do
    set :public_folder, File.join(__dir__, 'public')
    set :raise_errors, false
    set :root, __dir__
    set :show_exceptions, false
    set :static, true
    set :views, File.join(__dir__, 'views')
  end

  use Rack::Session::Cookie,
      expire_after: 14 * 24 * 60 * 60,
      httponly: true,
      key: 'subject_tutor.session',
      same_site: :lax,
      secret: Config.session_secret,
      secure: Config.production?

  helpers do
    def escape_html(text)
      ERB::Util.html_escape(text.to_s)
    end

    def render_markdown(text)
      Markdown.render(text)
    end

    def current_display_name
      session['display_name']
    end

    def local_mode?
      Config.local_mode?
    end
  end

  get '/health' do
    content_type :json
    JSON.generate(
      local: Config.local_mode?,
      ok: true,
      version: Config.app_version
    )
  end

  get '/privacy' do
    @page_title = 'Privacy Policy — Subject Tutor'
    erb :privacy, layout: :layout
  end

  get '/' do
    @page_title = 'Subject Tutor'
    erb :home, layout: :layout
  end
end
