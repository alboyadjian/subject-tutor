# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/ingestion/concept_map_synthesizer'

RSpec.describe Ingestion::ConceptMapSynthesizer do
  let(:llm_provider) { instance_double(LLM::GeminiAdapter) }
  let(:synthesizer) { described_class.new(llm_provider:) }

  it 'instructs the model to cite filenames, never raw material_ids, in Year 7 language' do
    captured_system = nil
    allow(llm_provider).to receive(:complete_json) do |**args|
      captured_system = args[:system]
      LLM::Response.new(
        text: '{}',
        data: { 'edges' => [], 'nodes' => [], 'source_notes' => [], 'worksheet_problems' => [] },
        usage: { total_tokens: 10 }, model: 'gemini', provider: 'gemini'
      )
    end

    synthesizer.synthesize!(domain: 'humanities', materials_summary: 'Summary', title: 'Egypt')

    expect(captured_system).to include('human-readable filename', 'never raw material_id',
                                       'Year 7-friendly', 'accurate fact')
  end

  it 'replaces leaked material_ids in top-level and node-level source_notes' do
    raw_data = {
      'edges' => [], 'worksheet_problems' => [],
      'nodes' => [{ 'concept_id' => 'c1', 'kind' => 'concept',
                    'source_notes' => ['mat_01ABC (slides.pptx) says graphite.'],
                    'summary' => 'Red granite', 'tier' => 'core', 'title' => 'Obelisks' }],
      'source_notes' => ['Contradiction in mat_01ABC: says graphite instead of granite.']
    }
    allow(llm_provider).to receive(:complete_json).and_return(
      LLM::Response.new(text: '{}', data: raw_data, usage: { total_tokens: 10 },
                        model: 'gemini', provider: 'gemini')
    )

    result = synthesizer.synthesize!(
      domain: 'humanities', material_filenames: { 'mat_01ABC' => 'slides.pptx' },
      materials_summary: 'Summary', title: 'Egypt'
    )

    expect([result['source_notes'], result['nodes'].first['source_notes']]).to eq(
      [['Contradiction in slides.pptx: says graphite instead of granite.'],
       ['slides.pptx says graphite.']]
    )
  end

  it 'leaves text untouched when material_filenames is empty or has no match' do
    note = 'Slides say 1648 instead of 1642.'
    sanitizer = Ingestion::SourceNoteSanitizer
    expect([sanitizer.replace_material_ids(note, {}),
            sanitizer.replace_material_ids(note, { 'mat_9' => 'a.pdf' })]).to eq([note, note])
  end
end
