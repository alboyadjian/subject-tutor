# frozen_string_literal: true

require_relative '../services/pii_guard'

module Schema
  PK = 'PK'
  SK = 'SK'
  GSI1_NAME = 'GSI1'
  GSI1PK = 'GSI1PK'
  GSI1SK = 'GSI1SK'
  GSI2_NAME = 'GSI2'
  GSI2PK = 'GSI2PK'
  GSI2SK = 'GSI2SK'
  TTL_ATTR = 'ttl_epoch'

  FORBIDDEN_PII_KEYS = PiiGuard::FORBIDDEN_PII_KEYS
  PlaintextPIIError = PiiGuard::PlaintextPIIError

  class << self
    def meta_pk = 'META'
    def allowlist_sk = 'ALLOWLIST'
    def initials_sk(initials) = "INITIALS##{initials}"
    def email_hmac_pk(hmac_hex) = "EMAIL_HMAC##{hmac_hex}"
    def account_sk = 'ACCOUNT'
    def study_group_pk(group_id = 'default') = "STUDY_GROUP##{group_id}"
    def student_pk(account_id) = "STUDENT##{account_id}"
    def profile_sk = 'PROFILE'
    def byok_sk = 'BYOK'
    def subject_sk(subject_id) = "SUBJECT##{subject_id}"
    def usage_sk(date_str) = "USAGE##{date_str}"
    def module_pk(module_id) = "MODULE##{module_id}"
    def module_meta_sk = 'META'
    def module_gsi1sk(subject_id, created_at) = "SUBJECT##{subject_id}#MODULE##{created_at}"
    def material_sk(material_id) = "MATERIAL##{material_id}"
    def concept_map_sk(version = 'v1') = "CONCEPT_MAP##{version}"
    def mastery_sk(concept_id) = "MASTERY##{concept_id}"
    def attempt_sk(timestamp_iso, attempt_id) = "ATTEMPT##{timestamp_iso}##{attempt_id}"
    def active_turn_sk = 'TURN#active'
    def feedback_pk(feedback_id) = "FEEDBACK##{feedback_id}"
    def feedback_meta_sk = 'META'
    def feedback_status_gsi1pk(status_name) = "FEEDBACK_STATUS##{status_name}"
    def feedback_gsi1sk(created_at, feedback_id) = "#{created_at}##{feedback_id}"
    def feedback_gsi2sk(created_at, feedback_id) = "FEEDBACK##{created_at}##{feedback_id}"

    def feedback_rate_limit_sk(bucket_key, hour_stamp)
      "RATE_LIMIT#FEEDBACK##{bucket_key}##{hour_stamp}"
    end

    def s3_student_prefix(account_id) = "students/#{account_id}/"

    def s3_raw_material_key(account_id, module_id, material_id, filename)
      "#{s3_student_prefix(account_id)}modules/#{module_id}/raw/#{material_id}/#{filename}"
    end

    def s3_normalized_bundle_key(account_id, module_id, material_id)
      "#{s3_student_prefix(account_id)}modules/#{module_id}/normalized/#{material_id}/bundle.json"
    end

    def s3_normalized_asset_key(account_id, module_id, material_id, filename)
      prefix = s3_student_prefix(account_id)
      "#{prefix}modules/#{module_id}/normalized/#{material_id}/assets/#{filename}"
    end

    def s3_normalized_unit_key(account_id, module_id, material_id, unit_index)
      prefix = s3_student_prefix(account_id)
      "#{prefix}modules/#{module_id}/normalized/#{material_id}/units/unit_#{unit_index}.json"
    end

    def assert_no_pii!(payload, path: '$')
      PiiGuard.check_payload!(payload, path:)
    end

    def assert_no_pii_in_update!(
      update_expression:,
      expression_attribute_names: nil,
      expression_attribute_values: nil
    )
      PiiGuard.check_update!(
        expression_attribute_names:,
        expression_attribute_values:,
        update_expression:
      )
    end
  end
end
