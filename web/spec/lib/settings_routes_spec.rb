# frozen_string_literal: true

require 'spec_helper'

RSpec.describe SettingsRoutes do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:kms_client) { instance_spy(Aws::KMS::Client) }
  let(:store) { Store.new(dynamodb: dynamodb_client, kms: kms_client, table_name: 'st-test') }
  let(:transport) { instance_double(LLM::HttpTransport) }
  let(:get_resp) { Struct.new(:item) }
  let(:encrypt_resp) { Struct.new(:ciphertext_blob) }
  let(:signed_session) do
    { 'account_id' => 'google_101', 'csrf_token' => 'tok',
      'display_name' => 'Student A', 'student_tag' => 'SA' }
  end

  before do
    App.set :store, store
    App.set :llm_transport, transport
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(nil))
  end

  after do
    App.set :store, nil
    App.set :llm_transport, nil
  end

  it 'redirects GET /settings to /login when signed out' do
    get '/settings'

    expect([last_response.status, last_response.location]).to eq([302, 'http://example.org/login'])
  end

  it 'renders password input with autocomplete=off and data-feedback-redact on GET /settings' do
    get '/settings', {}, 'rack.session' => signed_session

    expect([last_response.status, last_response.body]).to satisfy do |status, body|
      status == 200 && body.include?('type="password"') &&
        body.include?('autocomplete="off"') && body.include?('data-feedback-redact')
    end
  end

  it 'verifies and saves a BYOK key on POST /settings/byok without echoing plaintext' do
    allow(transport).to receive(:post_json).and_return(
      'choices' => [{ 'message' => { 'content' => 'OK' } }]
    )
    allow(kms_client).to receive(:encrypt).and_return(encrypt_resp.new('cipher-bytes'))

    post '/settings/byok',
         { _csrf: 'tok', api_key: 'sk-secret-9999', provider: 'openai' },
         'rack.session' => signed_session

    expect([last_response.status, last_response.location])
      .to eq([302, 'http://example.org/settings?saved=1'])
  end

  it 'returns 422 without echoing submitted plaintext key when verification fails' do
    allow(transport).to receive(:post_json).and_raise(LLM::AuthenticationError, 'HTTP 401')

    post '/settings/byok',
         { _csrf: 'tok', api_key: 'sk-never-echo-me', provider: 'openai' },
         'rack.session' => signed_session

    expect([last_response.status, last_response.body.include?('sk-never-echo-me')])
      .to eq([422, false])
  end

  it 'deletes the BYOK key on DELETE /settings/byok' do
    post '/settings/byok', { _csrf: 'tok', _method: 'DELETE' }, 'rack.session' => signed_session

    expect([last_response.status, last_response.location])
      .to eq([302, 'http://example.org/settings?removed=1'])
  end

  it 'renders a friendly Year 7 quota banner when QuotaExceededError is raised' do
    App.get('/_test_quota_boom') do
      raise UsageLimiter::QuotaExceededError.new(
        'You have done lots of studying today!',
        current: 151, limit: 150, metric: :study_turns, scope: :student
      )
    end

    get '/_test_quota_boom', {}, 'rack.session' => signed_session

    expect([last_response.status, last_response.body]).to satisfy do |status, body|
      status == 429 && body.include?('Time for a quick breather!') && body.include?('/settings')
    end
  end
end
