# frozen_string_literal: true

module Study
  # Prevents `reference_answer` strings from leaking into student-facing
  # Diagnostic prompts.
  module PromptGuard
    class << self
      # Returns true when `prompt_text` contains any `reference_answer` of at
      # least 12 characters from `concept_map`, ignoring case and extra spaces.
      #
      # Examples:
      #   map = { 'nodes' => [{ 'reference_answer' => 'Common denominators match.' }] }
      #   PromptGuard.leaks_reference?('Why do common denominators match?', concept_map: map)
      #   # => true
      #   PromptGuard.leaks_reference?('Why do we need matching parts?', concept_map: map)
      #   # => false
      def leaks_reference?(prompt_text, concept_map:)
        normalized_prompt = normalize(prompt_text)
        return false if normalized_prompt.empty?

        reference_strings(concept_map).any? do |ref|
          normalized_ref = normalize(ref)
          !normalized_ref.empty? && normalized_prompt.include?(normalized_ref)
        end
      end

      # Returns `prompt_text` unchanged unless `leaks_reference?` is true, in
      # which case it returns a safe fallback built only from `fallback_node`'s
      # title and summary.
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
