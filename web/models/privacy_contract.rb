# frozen_string_literal: true

module PrivacyContract
  EFFECTIVE_DATE = '2026-12-14'

  COOKIES = [
    { id: 'subject_tutor.session', match: 'subject_tutor.session',
      summary: 'Signed HttpOnly cookie (14-day TTL) holding display_name in the browser only.' }
  ].freeze

  LOCAL_STORAGE_KEYS = [
    { id: 'st_feedback_include_context', match: 'st_feedback_include_context',
      summary: 'Remembers Screen context sharing consent for Feedback reports.' },
    { id: 'st_capstone_draft', match: 'st_capstone_draft',
      summary: 'Saves your work-in-progress Capstone explanation draft in your browser.' }
  ].freeze

  DYNAMODB_ENTITY_FAMILIES = [
    { id: 'META', match: 'META',
      summary: 'App settings, allowlist digests, initials counters, 30-day quotas, ' \
               'and 2-hour feedback spam counters.' },
    { id: 'EMAIL_HMAC#', match: 'EMAIL_HMAC#',
      summary: 'Keyed HMAC-SHA256 email digest used to look up parent erasure requests.' },
    { id: 'STUDENT#', match: 'STUDENT#',
      summary: 'Account profile (google_<sub>, AB/AB2 tag), subjects, 30-day usage, and BYOK.' },
    { id: 'MODULE#', match: 'MODULE#',
      summary: 'Learning modules, material metadata, Concept maps, and Mastery progress.' },
    { id: 'STUDY_GROUP#', match: 'STUDY_GROUP#',
      summary: 'Shared Study group subjects and module listings (titles and topics only, ' \
               'never student answers or personal info).' },
    { id: 'FEEDBACK#', match: 'FEEDBACK#',
      summary: 'Write-only Feedback reports and optional Screen context (32 KB cap), ' \
               'anonymized to [erased] on deletion.' }
  ].freeze

  S3_PREFIXES = [
    { id: 'students/<account_id>/', match: 'students/<account_id>/',
      summary: 'Private encrypted S3 folder for uploaded Materials, bundles, and images.' }
  ].freeze

  EXTERNAL_ENDPOINTS = [
    { id: 'accounts.google.com', match: 'accounts.google.com',
      summary: 'Google sign-in page for school Google Workspace accounts.' },
    { id: 'oauth2.googleapis.com', match: 'oauth2.googleapis.com',
      summary: 'Google OAuth token exchange endpoint.' },
    { id: 'openidconnect.googleapis.com', match: 'openidconnect.googleapis.com',
      summary: 'Google OIDC userinfo endpoint used once at login.' },
    { id: 'generativelanguage.googleapis.com', match: 'generativelanguage.googleapis.com',
      summary: 'Default Gemini AI endpoint (course text/images only, never student PII).' },
    { id: 'api.openai.com', match: 'api.openai.com',
      summary: 'Optional parent-configured OpenAI BYOK endpoint.' },
    { id: 'api.anthropic.com', match: 'api.anthropic.com',
      summary: 'Optional parent-configured Anthropic BYOK endpoint.' },
    { id: 'cdn.jsdelivr.net', match: 'cdn.jsdelivr.net',
      summary: 'Serves KaTeX CSS and JavaScript for maths rendering.' }
  ].freeze

  FEEDBACK_CAPTURE_RULES = [
    { id: 'feedback_redact_attr', match: 'data-feedback-redact',
      summary: 'Redacts marked subtrees from Screen context capture.' },
    { id: 'feedback_password_exclude', match: 'type="password"',
      summary: 'Hard-excludes password inputs from Screen context capture.' },
    { id: 'feedback_context_cap', match: '32 KB',
      summary: 'Caps serialized Screen context JSON at 32 KB.' },
    { id: 'feedback_rate_limit', match: '10',
      summary: 'Limits Feedback report submissions to 10 per hour.' },
    { id: 'feedback_erasure_sentinel', match: '[erased]',
      summary: 'Anonymizes Feedback reports with [erased] on account deletion.' },
    { id: 'feedback_zero_item_omit', match: 'hide the consent box',
      summary: 'Hides Screen context opt-in and omits context on pages with zero items.' },
    { id: 'byok_kms_encryption', match: 'AWS KMS',
      summary: 'Encrypts parent BYOK keys with AWS KMS bound to account_id.' }
  ].freeze

  class << self
    def all_disclosures
      [
        *COOKIES.map { |entry| entry.merge(category: :cookie) },
        *LOCAL_STORAGE_KEYS.map { |entry| entry.merge(category: :local_storage) },
        *DYNAMODB_ENTITY_FAMILIES.map { |entry| entry.merge(category: :dynamodb) },
        # rubocop:disable Naming/VariableNumber
        *S3_PREFIXES.map { |entry| entry.merge(category: :s3) },
        # rubocop:enable Naming/VariableNumber
        *EXTERNAL_ENDPOINTS.map { |entry| entry.merge(category: :external_endpoint) },
        *FEEDBACK_CAPTURE_RULES.map { |entry| entry.merge(category: :feedback_capture) }
      ]
    end
  end
end
