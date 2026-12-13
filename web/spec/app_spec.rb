# frozen_string_literal: true

require 'spec_helper'

RSpec.describe App do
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
end
