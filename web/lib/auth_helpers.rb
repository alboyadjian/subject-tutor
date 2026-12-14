# frozen_string_literal: true

require 'rack/utils'
require 'securerandom'
require_relative '../models/allowlist'
require_relative '../models/student_account'

module AuthHelpers
  def escape_html(text)
    ERB::Util.html_escape(text.to_s)
  end

  def render_markdown(text)
    Markdown.render(text)
  end

  def current_display_name
    session['display_name']
  end

  def current_student_tag
    session['student_tag']
  end

  def current_account_id
    session['account_id']
  end

  def signed_in?
    !current_account_id.to_s.empty?
  end

  def local_mode?
    Config.local_mode?
  end

  def csrf_token
    session['csrf_token'] ||= SecureRandom.hex(32)
  end

  def valid_csrf_token?
    submitted = params['_csrf'] || request.env['HTTP_X_CSRF_TOKEN']
    expected = session['csrf_token'].to_s
    !expected.empty? && !submitted.to_s.empty? && Rack::Utils.secure_compare(expected, submitted)
  end

  def json_request?
    request.content_type.to_s.include?('application/json') ||
      request.env['HTTP_ACCEPT'].to_s.include?('application/json')
  end

  def json_halt(status_code, payload)
    content_type :json
    halt status_code, JSON.generate(payload)
  end

  def app_store
    settings.store || Store.new
  end

  def oauth_client
    settings.oauth_client || Oauth.new
  end

  def sign_in_session!(account_id:, display_name:, student_tag:)
    session.clear
    session['account_id'] = account_id
    session['display_name'] = display_name
    session['student_tag'] = student_tag
    session['csrf_token'] = SecureRandom.hex(32)
  end

  def valid_oauth_state?
    expected = session.delete('oauth_state').to_s
    actual = params['state'].to_s
    !expected.empty? && !actual.empty? && Rack::Utils.secure_compare(expected, actual)
  end

  def allowlist_permits?(identity)
    Allowlist.new(store: app_store).permitted?(
      email: identity[:email],
      email_verified: identity[:email_verified],
      hosted_domain: identity[:hosted_domain]
    )
  end

  def provision_student(identity)
    StudentAccount.new(store: app_store).provision!(
      account_id: identity[:account_id],
      email: identity[:email],
      family_name: identity[:family_name],
      full_name: identity[:display_name],
      given_name: identity[:given_name]
    )
  end
end
