# frozen_string_literal: true

module Study
  module PromptGuard
    class << self
      def leaks_reference?(prompt_text, concept_map:)
        normalized_prompt = normalize(prompt_text)
        return false if normalized_prompt.empty?

        reference_strings(concept_map).any? do |ref|
          normalized_ref = normalize(ref)
          !normalized_ref.empty? && normalized_prompt.include?(normalized_ref)
        end
      end

      def sanitize_prompt(prompt_text, concept_map:, fallback_node: nil)
        return prompt_text unless leaks_reference?(prompt_text, concept_map:)

        if fallback_node
          "Explain #{fallback_node['title']} in your own words (#{fallback_node['summary']})."
        else
          'In your own words, explain the main ideas you remember from this topic.'
        end
      end

      def reference_strings(concept_map)
        Array(concept_map['nodes']).filter_map do |node|
          ref = node['reference_answer'].to_s.strip
          ref.length >= 12 ? ref : nil
        end
      end

      def normalize(text)
        text.to_s.downcase.gsub(/\s+/, ' ').strip
      end
    end
  end
end
