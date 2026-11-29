# frozen_string_literal: true

require "json"
require "net/http"
require "uri"
require "securerandom"
require "openssl"
require "base64"
require "cgi"
require "aws-sdk-ssm"

module Placeholder
  COOKIE_NAME = "st_probe_session"

  module_function

  def process(event:, context:)
    event = stringify_keys(event)
    load_secrets!

    path = event["rawPath"].to_s
    path = "/" if path.empty?
    query = parse_query(event["rawQueryString"].to_s)
    session = read_session(event)

    case path
    when "/health"
      json_response(200, { ok: true, version: ENV["APP_VERSION"] || "oauth-probe", configured: oauth_configured? })
    when "/"
      render_home(session, query)
    when "/login", "/auth/google"
      start_oauth(session)
    when "/api/oauth/callback"
      handle_callback(session, query)
    when "/logout"
      html_response(302, "", headers: { "location" => "/" }, session: {})
    else
      html_response(404, "<h1>Not Found</h1>", session: session)
    end
  rescue StandardError => e
    html_response(
      500,
      page_layout("Error", "<div class='card error'><h2>Unexpected Error</h2><pre>#{h(e.class.name)}: #{h(e.message)}</pre><p><a class='btn' href='/'>Back to Home</a></p></div>"),
      session: session || {}
    )
  end

  def load_secrets!
    region = ENV["AWS_REGION"] || ENV["AWS_DEFAULT_REGION"] || "us-east-1"
    client = nil
    {
      "OAUTH_CLIENT_ID_PARAM" => "OAUTH_CLIENT_ID",
      "OAUTH_CLIENT_SECRET_PARAM" => "OAUTH_CLIENT_SECRET",
      "SESSION_SECRET_PARAM" => "SESSION_SECRET"
    }.each do |param_env, value_env|
      next unless ENV[value_env].to_s.empty? || ENV[value_env] == "REPLACE_ME"
      param_name = ENV[param_env].to_s
      next if param_name.empty?

      client ||= Aws::SSM::Client.new(region: region)
      resp = client.get_parameter(name: param_name, with_decryption: true)
      ENV[value_env] = resp.parameter.value
    rescue StandardError
      # Ignore if SSM fails; UI will display setup instructions
    end
  end

  def oauth_configured?
    id = ENV["OAUTH_CLIENT_ID"].to_s
    secret = ENV["OAUTH_CLIENT_SECRET"].to_s
    !id.empty? && id != "REPLACE_ME" && !secret.empty? && secret != "REPLACE_ME"
  end

  def public_url
    ENV.fetch("PUBLIC_URL", "").chomp("/")
  end

  def callback_url
    "#{public_url}/api/oauth/callback"
  end

  def start_oauth(session)
    unless oauth_configured?
      return html_response(302, "", headers: { "location" => "/?error=oauth_not_configured" }, session: session)
    end

    state = SecureRandom.hex(24)
    new_session = session.merge("oauth_state" => state)
    params = {
      client_id: ENV["OAUTH_CLIENT_ID"],
      redirect_uri: callback_url,
      response_type: "code",
      scope: ENV.fetch("OAUTH_SCOPES", "openid email profile"),
      state: state,
      access_type: "online",
      prompt: "select_account"
    }
    url = "#{ENV.fetch("OAUTH_AUTHORIZE_URL", "https://accounts.google.com/o/oauth2/v2/auth")}?#{URI.encode_www_form(params)}"
    html_response(302, "", headers: { "location" => url }, session: new_session)
  end

  def handle_callback(session, query)
    if query["error"]
      body = <<~HTML
        <div class="card error">
          <h2>Google OAuth Returned an Error</h2>
          <p><strong>Error code:</strong> <code>#{h(query["error"])}</code></p>
          <p><strong>Description:</strong> #{h(query["error_description"] || "No description provided by Google.")}</p>
          <p><a class="btn" href="/">Try Another Account</a></p>
        </div>
      HTML
      return html_response(200, page_layout("OAuth Error", body), session: session)
    end

    expected_state = session["oauth_state"].to_s
    actual_state = query["state"].to_s
    if expected_state.empty? || !secure_compare(expected_state, actual_state)
      body = <<~HTML
        <div class="card error">
          <h2>Invalid or Missing OAuth State</h2>
          <p>The session cookie did not match the OAuth callback state. Please start the sign-in flow again.</p>
          <p><a class="btn" href="/login">Retry Sign In</a></p>
        </div>
      HTML
      return html_response(400, page_layout("State Mismatch", body), session: {})
    end

    token_uri = URI(ENV.fetch("OAUTH_TOKEN_URL", "https://oauth2.googleapis.com/token"))
    token_req = Net::HTTP::Post.new(token_uri)
    token_req["Content-Type"] = "application/x-www-form-urlencoded"
    token_req["Accept"] = "application/json"
    token_req.body = URI.encode_www_form(
      grant_type: "authorization_code",
      client_id: ENV["OAUTH_CLIENT_ID"],
      client_secret: ENV["OAUTH_CLIENT_SECRET"],
      code: query["code"].to_s,
      redirect_uri: callback_url
    )
    token_res = Net::HTTP.start(token_uri.hostname, token_uri.port, use_ssl: true) { |http| http.request(token_req) }
    unless token_res.is_a?(Net::HTTPSuccess)
      raise "Token exchange failed (#{token_res.code}): #{token_res.body}"
    end
    tokens = JSON.parse(token_res.body)

    userinfo_uri = URI(ENV.fetch("OAUTH_USERINFO_URL", "https://openidconnect.googleapis.com/v1/userinfo"))
    ui_req = Net::HTTP::Get.new(userinfo_uri)
    ui_req["Authorization"] = "Bearer #{tokens["access_token"]}"
    ui_req["Accept"] = "application/json"
    ui_res = Net::HTTP.start(userinfo_uri.hostname, userinfo_uri.port, use_ssl: true) { |http| http.request(ui_req) }
    unless ui_res.is_a?(Net::HTTPSuccess)
      raise "Userinfo request failed (#{ui_res.code}): #{ui_res.body}"
    end
    profile = JSON.parse(ui_res.body)

    new_session = {
      "user" => {
        "sub" => profile["sub"],
        "email" => profile["email"],
        "email_verified" => profile["email_verified"],
        "name" => profile["name"],
        "hd" => profile["hd"],
        "signed_in_at" => Time.now.utc.iso8601
      }
    }
    html_response(302, "", headers: { "location" => "/" }, session: new_session)
  end

  def render_home(session, query)
    user = session["user"]
    body = if user
      account_type = user["hd"].to_s.empty? ? "Personal Google Account (Gmail)" : "Google Workspace Domain (#{user["hd"]})"
      <<~HTML
        <div class="card success">
          <h2>Signed In Successfully</h2>
          <table>
            <tr><th>Account Type</th><td><strong>#{h(account_type)}</strong></td></tr>
            <tr><th>Hosted Domain (<code>hd</code>)</th><td><code>#{h(user["hd"] || "(none — consumer Gmail)")}</code></td></tr>
            <tr><th>Email</th><td><code>#{h(user["email"])}</code> (verified: <code>#{h(user["email_verified"].to_s)}</code>)</td></tr>
            <tr><th>Display Name</th><td>#{h(user["name"])}</td></tr>
            <tr><th>Google Subject ID (<code>sub</code>)</th><td><code>#{h(user["sub"])}</code></td></tr>
            <tr><th>Signed In At</th><td><code>#{h(user["signed_in_at"])}</code></td></tr>
          </table>
          <p style="margin-top: 1.25rem;">
            <a class="btn" href="/login">Test Another Google Account</a>
            <a class="btn secondary" href="/logout">Sign Out</a>
          </p>
        </div>
      HTML
    elsif !oauth_configured?
      <<~HTML
        <div class="card warning">
          <h2>OAuth Credentials Not Configured Yet</h2>
          <p>The infrastructure is live at <code>#{h(public_url)}</code>, but the Google OAuth client ID and secret in SSM Parameter Store still hold placeholder values.</p>
          <p><strong>Callback URI to register in Google Cloud Console:</strong></p>
          <pre>#{h(callback_url)}</pre>
          <p><strong>SSM Parameters to populate:</strong></p>
          <pre>#{h(ENV["OAUTH_CLIENT_ID_PARAM"])}\n#{h(ENV["OAUTH_CLIENT_SECRET_PARAM"])}\n#{h(ENV["SESSION_SECRET_PARAM"])}</pre>
        </div>
      HTML
    else
      <<~HTML
        <div class="card">
          <h2>Google Workspace &amp; Gmail Sign-In Probe</h2>
          <p>Use this page to verify whether a student's school Google Workspace account (or a personal Gmail account) can complete the OAuth 2.0 login flow against <code>#{h(public_url)}</code>.</p>
          <p><a class="btn" href="/login">Sign in with Google</a></p>
        </div>
      HTML
    end

    html_response(200, page_layout("Subject Tutor — OAuth Sign-In Probe", body), session: session)
  end

  def page_layout(title, content)
    <<~HTML
      <!DOCTYPE html>
      <html lang="en">
      <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>#{h(title)}</title>
        <style>
          body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; max-width: 700px; margin: 2.5rem auto; padding: 0 1.25rem; color: #1f2937; background: #f9fafb; line-height: 1.5; }
          h1 { font-size: 1.4rem; margin-bottom: 1rem; color: #111827; }
          h2 { font-size: 1.15rem; margin-top: 0; }
          .card { background: #fff; border: 1px solid #e5e7eb; border-radius: 8px; padding: 1.5rem; box-shadow: 0 1px 2px rgba(0,0,0,0.04); }
          .card.success { border-left: 4px solid #10b981; }
          .card.error { border-left: 4px solid #ef4444; }
          .card.warning { border-left: 4px solid #f59e0b; }
          table { width: 100%; border-collapse: collapse; margin-top: 0.75rem; }
          th, td { text-align: left; padding: 0.5rem 0.6rem; border-bottom: 1px solid #f3f4f6; font-size: 0.92rem; }
          th { width: 38%; color: #4b5563; font-weight: 600; }
          pre, code { background: #f3f4f6; padding: 0.15rem 0.35rem; border-radius: 4px; font-size: 0.88rem; }
          pre { padding: 0.75rem; overflow-x: auto; }
          .btn { display: inline-block; background: #2563eb; color: #fff; text-decoration: none; padding: 0.55rem 1rem; border-radius: 6px; font-weight: 500; margin-right: 0.5rem; }
          .btn.secondary { background: #4b5563; }
        </style>
      </head>
      <body>
        <h1>Subject Tutor (dev) — Auth Probe</h1>
        #{content}
      </body>
      </html>
    HTML
  end

  def session_secret
    s = ENV["SESSION_SECRET"].to_s
    s = "dev-fallback-session-secret-must-be-at-least-64-bytes-long-for-hmac!!" if s.empty? || s == "REPLACE_ME"
    s
  end

  def read_session(event)
    raw_cookies = Array(event["cookies"]).dup
    header_cookie = (event["headers"] || {})["cookie"] || (event["headers"] || {})["Cookie"]
    raw_cookies.concat(header_cookie.to_s.split(";")) if header_cookie
    pair = raw_cookies.map(&:strip).find { |c| c.start_with?("#{COOKIE_NAME}=") }
    return {} unless pair

    val = pair.split("=", 2)[1].to_s
    payload_b64, sig = val.split(".", 2)
    return {} if payload_b64.to_s.empty? || sig.to_s.empty?

    expected_sig = OpenSSL::HMAC.hexdigest("SHA256", session_secret, payload_b64)
    return {} unless secure_compare(expected_sig, sig)

    JSON.parse(Base64.urlsafe_decode64(payload_b64))
  rescue StandardError
    {}
  end

  def bake_cookie(session)
    if session.nil? || session.empty?
      return "#{COOKIE_NAME}=; Path=/; Max-Age=0; HttpOnly; Secure; SameSite=Lax"
    end

    payload_b64 = Base64.urlsafe_encode64(JSON.generate(session), padding: false)
    sig = OpenSSL::HMAC.hexdigest("SHA256", session_secret, payload_b64)
    "#{COOKIE_NAME}=#{payload_b64}.#{sig}; Path=/; Max-Age=86400; HttpOnly; Secure; SameSite=Lax"
  end

  def html_response(status, body, headers: {}, session: nil)
    resp = {
      "statusCode" => status,
      "headers" => { "content-type" => "text/html; charset=utf-8" }.merge(headers),
      "body" => body,
      "isBase64Encoded" => false
    }
    resp["cookies"] = [bake_cookie(session)] unless session.nil?
    resp
  end

  def json_response(status, payload)
    {
      "statusCode" => status,
      "headers" => { "content-type" => "application/json; charset=utf-8" },
      "body" => JSON.generate(payload),
      "isBase64Encoded" => false
    }
  end

  def parse_query(qs)
    URI.decode_www_form(qs).to_h
  rescue StandardError
    {}
  end

  def secure_compare(a, b)
    return false unless a.bytesize == b.bytesize
    OpenSSL.fixed_length_secure_compare(a, b)
  rescue StandardError
    a == b
  end

  def h(str)
    CGI.escapeHTML(str.to_s)
  end

  def stringify_keys(obj)
    case obj
    when Hash
      obj.each_with_object({}) { |(k, v), memo| memo[k.to_s] = stringify_keys(v) }
    when Array
      obj.map { |v| stringify_keys(v) }
    else
      obj
    end
  end
end
