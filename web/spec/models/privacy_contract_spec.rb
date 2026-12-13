# frozen_string_literal: true

require 'spec_helper'

RSpec.describe PrivacyContract do
  it 'declares a non-empty EFFECTIVE_DATE' do
    expect(described_class::EFFECTIVE_DATE).to match(/\A\d{4}-\d{2}-\d{2}\z/)
  end

  it 'exposes GET /privacy pre-login with EFFECTIVE_DATE and every declared disclosure' do
    get '/privacy'
    body = CGI.unescapeHTML(last_response.body)

    missing_disclosures = described_class.all_disclosures.reject do |disclosure|
      body.include?(disclosure[:match])
    end

    expect(
      [last_response.status, body.include?(described_class::EFFECTIVE_DATE), missing_disclosures]
    ).to eq([200, true, []])
  end
end
