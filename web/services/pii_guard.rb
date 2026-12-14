# frozen_string_literal: true

# Enforces the zero-plaintext-PII storage invariant before DynamoDB writes and
# CloudWatch log emission.
module PiiGuard
  FORBIDDEN_PII_KEYS = %w[
    email
    name
    display_name
    displayName
    given_name
    givenName
    family_name
    familyName
    full_name
    fullName
  ].freeze

  FORBIDDEN_PII_KEYS_LOWER = FORBIDDEN_PII_KEYS.map(&:downcase).freeze

  class PlaintextPIIError < StandardError; end

  class << self
    # Recursively checks hashes and arrays and raises `PlaintextPIIError` if any
    # key matches `FORBIDDEN_PII_KEYS` (case-insensitive).
    #
    # Examples:
    #   PiiGuard.check_payload!({ 'student_tag' => 'SA' }) # => nil
    #   PiiGuard.check_payload!({ 'email' => 'a@b.com' })  # raises PlaintextPIIError
    def check_payload!(payload, path: '$')
      case payload
      when Hash
        check_hash!(payload, path)
      when Array
        payload.each_with_index do |entry, index|
          check_payload!(entry, path: "#{path}[#{index}]")
        end
      end
      nil
    end

    # Validates `update_expression`, attribute names, and attribute values for
    # forbidden PII keys, raising `PlaintextPIIError` on any match.
    def check_update!(
      update_expression:,
      expression_attribute_names: nil,
      expression_attribute_values: nil
    )
      check_attribute_names!(expression_attribute_names)
      check_payload!(expression_attribute_values, path: '$.expression_attribute_values')
      check_expression_assignments!(update_expression)
      nil
    end

    private def check_hash!(hash_payload, path)
      hash_payload.each do |raw_key, nested|
        key_name = raw_key.to_s
        if forbidden_key?(key_name)
          raise PlaintextPIIError, "Refusing forbidden PII key '#{key_name}' at #{path}"
        end

        check_payload!(nested, path: "#{path}.#{key_name}")
      end
    end

    private def check_attribute_names!(attribute_names)
      return unless attribute_names.is_a?(Hash)

      attribute_names.each do |placeholder, attribute_name|
        clean_name = attribute_name.to_s.delete_prefix('#')
        next unless forbidden_key?(clean_name)

        raise PlaintextPIIError,
              "Refusing forbidden PII attribute '#{attribute_name}' via #{placeholder}"
      end
    end

    private def check_expression_assignments!(update_expression)
      assignments = update_expression.to_s.scan(/\b([A-Za-z_][A-Za-z0-9_]*)\s*(?:=|\+=|-=)/)
      assignments.flatten.each do |identifier|
        next if %w[SET REMOVE ADD DELETE].include?(identifier.upcase)
        next unless forbidden_key?(identifier)

        raise PlaintextPIIError,
              "Refusing forbidden PII attribute '#{identifier}' in update_expression"
      end
    end

    private def forbidden_key?(key_name)
      FORBIDDEN_PII_KEYS_LOWER.include?(key_name.to_s.downcase)
    end
  end
end
