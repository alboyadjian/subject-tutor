# frozen_string_literal: true

require 'spec_helper'
require_relative '../../lib/oauth'

RSpec.describe Oauth do
  let(:ok_response) { Struct.new(:body, :code) }
  let(:error_response) { Struct.new(:body, :code) }

  before do
    ENV['OAUTH_CLIENT_ID'] = 'test-client-id'
    ENV['OAUTH_CLIENT_SECRET'] = 'test-client-secret'
    ENV['PUBLIC_URL'] = 'https://tutor.example.test'
  end

  describe '#authorize_url' do
    it 'includes client_id, callback redirect_uri, scopes, and state' do
      url = described_class.new.authorize_url(state: 'state-123')

      expect(url).to include(
        'client_id=test-client-id',
        'redirect_uri=https%3A%2F%2Ftutor.example.test%2Fapi%2Foauth%2Fcallback',
        'scope=openid+email+profile',
        'state=state-123'
      )
    end
  end

  describe '#authenticate!' do
    it 'exchanges the code and returns normalized OIDC identity fields' do
      token_http = ok_response.new('{"access_token":"tok-1"}', '200')
      userinfo_body = '{"sub":"12345","email":"a@school.test",' \
                      '"email_verified":true,"name":"Student A","hd":"school.test"}'
      userinfo_http = ok_response.new(userinfo_body, '200')
      allow(token_http).to receive(:is_a?).with(Net::HTTPSuccess).and_return(true)
      allow(userinfo_http).to receive(:is_a?).with(Net::HTTPSuccess).and_return(true)

      requester = ->(uri, _req) { uri.path.include?('token') ? token_http : userinfo_http }
      identity = described_class.new(http_requester: requester).authenticate!(code: 'code-1')

      expect(identity).to include(
        account_id: 'google_12345',
        display_name: 'Student A',
        email: 'a@school.test',
        email_verified: true,
        hosted_domain: 'school.test'
      )
    end

    it 'raises Oauth::Error when token exchange fails' do
      bad_http = error_response.new('bad_request', '400')
      allow(bad_http).to receive(:is_a?).with(Net::HTTPSuccess).and_return(false)
      requester = ->(_uri, _req) { bad_http }

      expect do
        described_class.new(http_requester: requester).authenticate!(code: 'bad')
      end.to raise_error(Oauth::Error, /Token exchange failed/)
    end
  end
end
