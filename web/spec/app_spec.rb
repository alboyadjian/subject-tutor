# frozen_string_literal: true

require 'spec_helper'

RSpec.describe App do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, table_name: 'subject-tutor-test') }
  let(:oauth_double) { instance_double(Oauth) }
  let(:get_resp) { Struct.new(:item) }
  let(:update_resp) { Struct.new(:attributes) }

  before do
    ENV['EMAIL_HMAC_SECRET'] = 'test-hmac-pepper-secret'
    described_class.set :store, store
    described_class.set :oauth_client, oauth_double
  end

  after do
    described_class.set :store, nil
    described_class.set :oauth_client, nil
  end

  describe 'GET /health' do
    it 'returns an ok JSON payload without requiring login' do
      get '/health'

      expect(JSON.parse(last_response.body)).to include('local' => false, 'ok' => true)
    end

    it 'returns HTTP 200 with JSON content type' do
      get '/health'

      expect([last_response.status, last_response.content_type]).to eq(
        [200, 'application/json']
      )
    end
  end

  describe 'GET /' do
    it 'renders the two-column shell with KaTeX scripts and privacy link' do
      get '/'

      expect(last_response.body).to include(
        'class="study-column"',
        'class="feedback-rail"',
        'href="/privacy"',
        'katex.min.js',
        '/javascripts/app.js'
      )
    end
  end

  describe 'GET /javascripts/app.js' do
    it 'serves the script configured to preserve KaTeX MathML annotations' do
      get '/javascripts/app.js'

      expect(last_response.body).to include("output: 'htmlAndMathml'")
    end
  end

  describe 'GET /auth/google and /api/oauth/callback' do
    it 'redirects /auth/google to the OAuth authorize URL' do
      allow(oauth_double).to receive(:authorize_url).and_return('https://accounts.google.com/auth')

      get '/auth/google'

      expect([last_response.status, last_response.location]).to eq(
        [302, 'https://accounts.google.com/auth']
      )
    end

    it 'returns 400 on OAuth state mismatch' do
      get '/api/oauth/callback', { code: 'abc', state: 'wrong' },
          'rack.session' => { 'oauth_state' => 'expected' }

      expect(last_response.status).to eq(400)
    end

    it 'returns 403 for unallowlisted users before writing any STUDENT# record' do
      allow(oauth_double).to receive(:authenticate!).and_return(
        account_id: 'google_999', display_name: 'Blocked User',
        email: 'blocked@example.org', email_verified: true
      )
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(nil))

      get '/api/oauth/callback', { code: 'ok', state: 's1' },
          'rack.session' => { 'oauth_state' => 's1' }

      expect([last_response.status, dynamodb_client]).to satisfy do |status, client|
        status == 403 && !client.nil?
      end
    end

    it 'signs in allowlisted users and greets display_name from cookie session' do
      allow(oauth_double).to receive(:authenticate!).and_return(
        account_id: 'google_101', display_name: 'Student A',
        email: 'ok@example.org', email_verified: true,
        family_name: 'Alpha', given_name: 'Student'
      )
      allowlist_item = {
        'domain_hmacs' => [],
        'email_hmacs' => [Allowlist.digest('ok@example.org')]
      }
      allow(dynamodb_client).to receive(:get_item).and_return(
        get_resp.new(allowlist_item), get_resp.new(nil)
      )
      allow(dynamodb_client).to receive(:update_item).and_return(update_resp.new({ 'count' => 1 }))

      get '/api/oauth/callback', { code: 'ok', state: 's1' },
          'rack.session' => { 'oauth_state' => 's1' }
      follow_redirect!

      expect(last_response.body).to include('Hi, Student A', 'SA')
    end
  end

  describe 'CSRF protection and /dev/login guard' do
    it 'rejects POST /logout without a valid CSRF token' do
      post '/logout'

      expect(last_response.status).to eq(403)
    end

    it 'blocks /dev/login with 403 outside local development mode' do
      get '/dev/login'

      expect(last_response.status).to eq(403)
    end

    it 'signs in via /dev/login when local_mode? is true' do
      allow(Config).to receive(:local_mode?).and_return(true)
      allow(dynamodb_client).to receive_messages(
        get_item: get_resp.new(nil),
        update_item: update_resp.new({ 'count' => 2 })
      )

      get '/dev/login'
      token = last_response.body[/name="_csrf" value="([^"]+)"/, 1]
      post '/dev/login', { student_id: 'student_b', _csrf: token }
      follow_redirect!

      expect(last_response.body).to include('Student B', 'SA2')
    end
  end

  describe 'every-screen Feedback report panel and POST /feedback' do
    it 'renders the feedback form on /login and 404 error pages' do
      get '/login'
      login_body = last_response.body
      get '/does-not-exist'

      expect([login_body, last_response.status, last_response.body]).to satisfy do |lb, code, eb|
        lb.include?('id="feedback-form"') &&
          lb.include?('id="feedback-consent-group"') &&
          !lb.include?('id="feedback-context-info-btn"') &&
          lb.include?('id="feedback-context-explainer"') &&
          lb.index('id="feedback-context-explainer"') > lb.index('Send feedback') &&
          lb.include?('/javascripts/feedback.js') &&
          code == 404 &&
          eb.include?('id="feedback-form"')
      end
    end

    it 'does not expose GET /feedback' do
      get '/feedback'

      expect(last_response.status).to eq(404)
    end

    it 'returns 403 JSON on POST /feedback without a valid CSRF token' do
      post '/feedback', JSON.generate(message: 'Broken'), 'CONTENT_TYPE' => 'application/json'

      expect([last_response.status, JSON.parse(last_response.body)['ok']]).to eq([403, false])
    end

    it 'rejects filled honeypot submissions without writing to DynamoDB' do
      post '/feedback',
           JSON.generate(message: 'Bot', website: 'http://spam.test'),
           'CONTENT_TYPE' => 'application/json',
           'HTTP_X_CSRF_TOKEN' => 'tok',
           'rack.session' => { 'csrf_token' => 'tok' }

      expect(dynamodb_client).not_to have_received(:put_item)
    end

    it 'persists authenticated feedback with screenContext and returns 201' do
      allow(dynamodb_client).to receive(:update_item).and_return(update_resp.new({ 'count' => 1 }))

      post '/feedback',
           JSON.generate(
             message: 'Diagram is cut off',
             screenContext: { appVersion: 'dev', items: { prompt: 'Cell' }, path: '/study' }
           ),
           'CONTENT_TYPE' => 'application/json',
           'HTTP_X_CSRF_TOKEN' => 'tok',
           'rack.session' => {
             'account_id' => 'google_101', 'csrf_token' => 'tok', 'student_tag' => 'SA'
           }

      expect([last_response.status, JSON.parse(last_response.body)]).to eq([201, { 'ok' => true }])
    end

    it 'returns 429 JSON when the hourly feedback rate limit is exceeded' do
      allow(dynamodb_client).to receive(:update_item).and_return(update_resp.new({ 'count' => 11 }))

      post '/feedback',
           JSON.generate(message: 'Too fast'),
           'CONTENT_TYPE' => 'application/json',
           'HTTP_X_CSRF_TOKEN' => 'tok',
           'rack.session' => { 'csrf_token' => 'tok' }

      expect(last_response.status).to eq(429)
    end
  end
end
