# frozen_string_literal: true

require_relative '../../models/material'

module Ingestion
  module SourceNoteSanitizer
    MAT_ID_PATTERN = /\bmat_[A-Za-z0-9]+\b/

    class << self
      def replace_material_ids(text, material_filenames)
        result = text.to_s
        return result if material_filenames.nil? || material_filenames.empty?

        sorted_pairs(material_filenames).reduce(result) do |acc, (id, name)|
          substitute_material_id(acc, id, name)
        end
      end

      def sanitize_map(data, material_filenames)
        return data if material_filenames.nil? || material_filenames.empty?

        notes = Array(data['source_notes']).map do |note|
          replace_material_ids(note, material_filenames)
        end
        nodes = Array(data['nodes']).map { |node| sanitize_node(node, material_filenames) }
        data.merge('nodes' => nodes, 'source_notes' => notes)
      end

      def filenames_for_map(store:, module_id:, concept_map:)
        return {} unless concept_map
        return {} unless all_notes(concept_map).any? { |note| note.to_s.match?(MAT_ID_PATTERN) }

        Array(Material.new(store:).list(module_id)).to_h do |mat|
          [mat['material_id'].to_s, mat['filename'].to_s]
        end
      end

      private def sanitize_node(node, material_filenames)
        return node unless node.key?('source_notes')

        cleaned = Array(node['source_notes']).map do |note|
          replace_material_ids(note, material_filenames)
        end
        node.merge('source_notes' => cleaned)
      end

      private def all_notes(concept_map)
        node_notes = Array(concept_map['nodes']).flat_map { |node| Array(node['source_notes']) }
        Array(concept_map['source_notes']) + node_notes
      end

      private def sorted_pairs(material_filenames)
        pairs = material_filenames.filter_map do |id, name|
          id_str = id.to_s.strip
          name_str = name.to_s.strip
          [id_str, name_str] unless id_str.empty? || name_str.empty?
        end
        pairs.sort_by { |id_str, _| -id_str.length }
      end

      private def substitute_material_id(text, id, name)
        escaped_id = Regexp.escape(id)
        escaped_name = Regexp.escape(name)
        text.gsub(/\b#{escaped_id}\s*\(#{escaped_name}\)/, name)
            .gsub(/\b#{escaped_id}\b/, name)
      end
    end
  end
end
