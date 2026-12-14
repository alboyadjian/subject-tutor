# frozen_string_literal: true

require 'base64'
require 'spec_helper'
require 'stringio'
require 'zip'
require_relative '../../../lib/ingestion/pptx_extractor'

RSpec.describe Ingestion::PptxExtractor do
  let(:s3_client) { Aws::S3::Client.new(stub_responses: true) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber

  let(:recording_provider_class) do
    Class.new do
      attr_reader :calls

      def initialize
        @calls = []
        @mutex = Mutex.new
      end

      def complete_text(**kwargs)
        @mutex.synchronize { @calls << kwargs }
        LLM::Response.new(text: 'Diagram notes', data: nil, usage: { total_tokens: 15 },
                          model: 'gemini-3.5-flash-lite', provider: 'gemini')
      end
    end
  end

  def build_multi_image_pptx
    tiny_png = Base64.decode64(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a8b8AAAAASUVORK5CYII='
    )
    buffer = Zip::OutputStream.write_buffer do |zip|
      (1..3).each { |num| write_slide_entry(zip, num) }
      zip.put_next_entry('ppt/media/image1.png')
      zip.write(tiny_png)
    end
    buffer.string
  end

  def write_slide_entry(zip, num)
    zip.put_next_entry("ppt/slides/slide#{num}.xml")
    zip.write("<p:sld xmlns:p='http://schemas.openxmlformats.org/presentationml/2006/main' " \
              "xmlns:a='http://schemas.openxmlformats.org/drawingml/2006/main'>" \
              "<p:cSld><p:spTree><p:sp><p:txBody><a:p><a:r><a:t>Slide #{num}</a:t></a:r></a:p>" \
              '</p:txBody></p:sp></p:spTree></p:cSld></p:sld>')
    zip.put_next_entry("ppt/slides/_rels/slide#{num}.xml.rels")
    rel_type = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/image'
    zip.write("<Relationships xmlns='http://schemas.openxmlformats.org/package/2006/" \
              "relationships'><Relationship Id='rId1' Type='#{rel_type}' " \
              "Target='../media/image1.png'/></Relationships>")
  end

  it 'processes multi-slide vision calls concurrently and preserves slide order' do
    provider = recording_provider_class.new
    result = described_class.new(llm_provider: provider, store:).extract(
      account_id: 'g1', material_id: 'mat1', module_id: 'm1', raw_bytes: build_multi_image_pptx
    )

    expect([result['vision_calls'], result['units'].map { |u| u['unit_index'] },
            provider.calls.map { |c| [c[:max_tokens], c[:thinking_level]] }.uniq]).to eq(
              [3, [1, 2, 3], [[4096, :minimal]]]
            )
  end

  it 'resumes from UnitCheckpoint without re-calling vision on completed slides' do
    # rubocop:disable Naming/VariableNumber
    mem_store = Store.new(dynamodb: instance_spy(Aws::DynamoDB::Client), s3: s3_client,
                          table_name: 'st-test')
    # rubocop:enable Naming/VariableNumber
    unit_one = { 'asset_keys' => [], 'markdown' => 'S1', 'notes' => '', 'skip_assessment' => false,
                 'unit_index' => 1 }
    unit_two = unit_one.merge('markdown' => 'S2', 'unit_index' => 2)
    s3_client.stub_responses(:get_object, { body: JSON.generate('unit' => unit_one) },
                             { body: JSON.generate('unit' => unit_two) })
    checkpoint = Ingestion::UnitCheckpoint.new(
      account_id: 'g1', module_id: 'm1', store: mem_store,
      material: { 'completed_units' => { '1' => true, '2' => true }, 'material_id' => 'mat1' }
    )
    provider = recording_provider_class.new

    result = described_class.new(llm_provider: provider, store: mem_store).extract(
      account_id: 'g1', checkpoint:, material_id: 'mat1', module_id: 'm1',
      raw_bytes: build_multi_image_pptx
    )

    expect([result['vision_calls'], provider.calls.size,
            result['units'].map { |u| u['unit_index'] }]).to eq([1, 1, [1, 2, 3]])
  end
end
