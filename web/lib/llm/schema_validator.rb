# frozen_string_literal: true

require_relative 'errors'

module LLM
  module SchemaValidator
    TYPE_CHECKS = {
      'array' => ->(val) { val.is_a?(Array) },
      'boolean' => ->(val) { val.is_a?(TrueClass) || val.is_a?(FalseClass) },
      'integer' => ->(val) { val.is_a?(Integer) },
      'null' => :nil?.to_proc,
      'number' => ->(val) { val.is_a?(Numeric) },
      'object' => ->(val) { val.is_a?(Hash) },
      'string' => ->(val) { val.is_a?(String) }
    }.freeze

    class << self
      def validate!(value, schema, path: '$')
        return value unless schema.is_a?(Hash)

        check_type!(value, schema['type'] || schema[:type], path)
        check_enum!(value, schema['enum'] || schema[:enum], path)
        check_object!(value, schema, path) if value.is_a?(Hash)
        check_array!(value, schema, path) if value.is_a?(Array)
        value
      end

      private def check_type!(value, expected_type, path)
        return if expected_type.nil?

        checker = TYPE_CHECKS[expected_type.to_s]
        return if checker&.call(value)

        raise InvalidResponseError, "Expected #{expected_type} at #{path}, got #{value.class}"
      end

      private def check_enum!(value, allowed, path)
        return unless allowed.is_a?(Array) && !allowed.include?(value)

        raise InvalidResponseError, "Value #{value.inspect} at #{path} is not in #{allowed.inspect}"
      end

      private def check_object!(hash_value, schema, path)
        Array(schema['required'] || schema[:required]).each do |raw_key|
          key = raw_key.to_s
          next if hash_value.key?(key)

          raise InvalidResponseError, "Missing required key '#{key}' at #{path}"
        end

        validate_properties!(hash_value, schema['properties'] || schema[:properties], path)
      end

      private def validate_properties!(hash_value, properties, path)
        return unless properties.is_a?(Hash)

        properties.each do |prop_key, prop_schema|
          key = prop_key.to_s
          validate!(hash_value[key], prop_schema, path: "#{path}.#{key}") if hash_value.key?(key)
        end
      end

      private def check_array!(array_value, schema, path)
        item_schema = schema['items'] || schema[:items]
        return unless item_schema

        array_value.each_with_index do |entry, idx|
          validate!(entry, item_schema, path: "#{path}[#{idx}]")
        end
      end
    end
  end
end
