# frozen_string_literal: true

require 'spec_helper'
require_relative '../../lambda_handler'

RSpec.describe SubjectTutor::AwsHandler do
  it 'does not define top-level LambdaHandler' do
    expect(Object.const_defined?(:LambdaHandler)).to be(false)
  end

  describe '.process' do
    let(:health_event) do
      {
        'headers' => { 'host' => 'example.execute-api.us-east-1.amazonaws.com' },
        'rawPath' => '/health',
        'rawQueryString' => '',
        'requestContext' => { 'http' => { 'method' => 'GET' } }
      }
    end

    let(:privacy_event) do
      {
        'headers' => { 'host' => 'example.execute-api.us-east-1.amazonaws.com' },
        'rawPath' => '/privacy',
        'rawQueryString' => '',
        'requestContext' => { 'http' => { 'method' => 'GET' } }
      }
    end

    let(:cookie_event) do
      {
        'cookies' => ['subject_tutor.session=existing', 'pref=1'],
        'headers' => { 'cookie' => 'extra=2', 'host' => 'tutor.example.com' },
        'rawPath' => '/',
        'requestContext' => { 'http' => { 'method' => 'GET' } }
      }
    end

    let(:encoded_post_event) do
      {
        'body' => Base64.strict_encode64('hello=world'),
        'headers' => {
          'content-type' => 'application/x-www-form-urlencoded',
          'host' => 'tutor.example.com'
        },
        'isBase64Encoded' => true,
        'rawPath' => '/test',
        'requestContext' => { 'http' => { 'method' => 'POST' } }
      }
    end

    it 'returns an ok JSON response for HTTP API v2 GET /health' do
      response = described_class.process(context: nil, event: health_event)

      expect(JSON.parse(response['body'])).to include('ok' => true)
    end

    it 'renders the privacy page for HTTP API v2 GET /privacy' do
      response = described_class.process(context: nil, event: privacy_event)

      expect(response['body']).to include('Privacy Policy')
    end

    it 'forwards event cookies and header cookies into HTTP_COOKIE' do
      received_cookie = nil
      allow(App).to receive(:call) do |rack_env|
        received_cookie = rack_env['HTTP_COOKIE']
        [200, { 'content-type' => 'text/plain' }, ['ok']]
      end

      described_class.process(context: nil, event: cookie_event)

      expect(received_cookie).to eq('subject_tutor.session=existing; pref=1; extra=2')
    end

    it 'extracts Rack Set-Cookie headers into the HTTP API v2 cookies array' do
      cookie_headers = [
        'subject_tutor.session=abc123; Path=/; HttpOnly',
        'other_cookie=xyz; Path=/; SameSite=Lax'
      ]
      allow(App).to receive(:call).and_return(
        [200, { 'content-type' => 'text/plain', 'set-cookie' => cookie_headers }, ['ok']]
      )

      response = described_class.process(context: nil, event: cookie_event)

      expect(response.slice('cookies', 'headers')).to eq(
        'cookies' => cookie_headers,
        'headers' => { 'content-type' => 'text/plain' }
      )
    end

    it 'decodes base64-encoded request bodies into rack.input' do
      received_body = nil
      allow(App).to receive(:call) do |rack_env|
        received_body = rack_env['rack.input'].read
        [200, { 'content-type' => 'text/plain' }, ['ok']]
      end

      described_class.process(context: nil, event: encoded_post_event)

      expect(received_body).to eq('hello=world')
    end

    it 'forwards requestContext.http.sourceIp into REMOTE_ADDR' do
      received_ip = nil
      event_with_ip = {
        'headers' => { 'host' => 'tutor.example.com' },
        'rawPath' => '/feedback',
        'requestContext' => { 'http' => { 'method' => 'POST', 'sourceIp' => '203.0.113.42' } }
      }
      allow(App).to receive(:call) do |rack_env|
        received_ip = rack_env['REMOTE_ADDR']
        [200, { 'content-type' => 'application/json' }, ['{}']]
      end

      described_class.process(context: nil, event: event_with_ip)

      expect(received_ip).to eq('203.0.113.42')
    end

    it 'dispatches internal async job_type events to Jobs::Runner.execute_event' do
      allow(Jobs::Runner).to receive(:execute_event).and_return(true)

      response = described_class.process(
        context: nil,
        event: { 'job_type' => 'ingest_module', 'payload' => { 'module_id' => 'm1' } }
      )

      expect(response).to eq('job_type' => 'ingest_module', 'ok' => true)
    end

    it 'returns ok: false without re-raising when an async job fails with StandardError' do
      allow(Jobs::Runner).to receive(:execute_event).and_raise(LLM::RequestError, 'HTTP 503')

      response = described_class.process(
        context: nil,
        event: { 'job_type' => 'ingest_module', 'payload' => { 'module_id' => 'm1' } }
      )

      expect(response).to eq(
        'error' => 'LLM::RequestError', 'job_type' => 'ingest_module', 'ok' => false
      )
    end

    it 're-raises ArgumentError for unknown async job_type values' do
      allow(Jobs::Runner).to receive(:execute_event).and_raise(ArgumentError, 'Unknown job_type')

      expect do
        described_class.process(context: nil, event: { 'job_type' => 'bogus', 'payload' => {} })
      end.to raise_error(ArgumentError)
    end
  end
end
