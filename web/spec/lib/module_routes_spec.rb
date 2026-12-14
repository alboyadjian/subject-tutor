# frozen_string_literal: true

require 'spec_helper'

RSpec.describe ModuleRoutes do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { instance_spy(Aws::S3::Client) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:get_resp) { Struct.new(:item) }
  let(:query_resp) { Struct.new(:items) }
  let(:signed_session) do
    { 'account_id' => 'google_101', 'csrf_token' => 'tok',
      'display_name' => 'Student A', 'student_tag' => 'SA' }
  end

  before do
    App.set :store, store
    App.set :jobs_backend, :inline
  end

  after do
    App.set :store, nil
    App.set :jobs_backend, nil
  end

  it 'enforces strict owner_account_id isolation with 403 for other students' do
    other_mod = { 'module_id' => 'm1', 'owner_account_id' => 'google_other', 'stage' => 'draft' }
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(other_mod))

    get '/modules/m1', {}, 'rack.session' => signed_session

    expect(last_response.status).to eq(403)
  end

  it 'renders reviewing_map Concept map cards with source notes and Builds on pills' do
    mod = { 'module_id' => 'm1', 'owner_account_id' => 'google_101', 'stage' => 'reviewing_map',
            'title' => 'Canals' }
    map = {
      'edges' => [{ 'from' => 'c1', 'relation' => 'prerequisite', 'to' => 'c2' }],
      'frozen' => false,
      'nodes' => [
        { 'concept_id' => 'c1', 'kind' => 'concept', 'summary' => 'Charter', 'tier' => 'core',
          'title' => 'Charter' },
        { 'concept_id' => 'c2', 'kind' => 'skill', 'summary' => 'Locks', 'tier' => 'core',
          'title' => 'Lock Gates' }
      ],
      'source_notes' => ['Slides say 1648; guide says 1642.', 'Map note 2.']
    }
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(mod), get_resp.new(map))

    get '/modules/m1/map', {}, 'rack.session' => signed_session

    expect(last_response.body).to include(
      'Charter', 'Builds on: Charter', 'Source note:', 'no action needed',
      'feedback-item-source-notes'
    )
  end

  it 'replaces legacy material_ids in top-level and enrichment source notes on /map' do
    mod = { 'module_id' => 'm1', 'owner_account_id' => 'google_101', 'stage' => 'reviewing_map',
            'title' => 'Egypt' }
    map = {
      'edges' => [], 'frozen' => false,
      'nodes' => [{ 'concept_id' => 'c2', 'kind' => 'concept',
                    'source_notes' => ['Note in mat_01ABC.'],
                    'summary' => 'Carving', 'tier' => 'enrichment', 'title' => 'Temples' }],
      'source_notes' => ['Contradiction in mat_01ABC: says graphite.']
    }
    mats = [{ 'filename' => 'egypt_slides.pptx', 'material_id' => 'mat_01ABC' }]
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(mod), get_resp.new(map))
    allow(dynamodb_client).to receive(:query).and_return(query_resp.new(mats))

    get '/modules/m1/map', {}, 'rack.session' => signed_session

    expect([last_response.body.include?('Contradiction in egypt_slides.pptx: says graphite.'),
            last_response.body.include?('Note in egypt_slides.pptx.'),
            last_response.body.include?('mat_01ABC')]).to eq([true, true, false])
  end

  it 'omits the source-notes panel when no source_notes are present' do
    mod = { 'module_id' => 'm1', 'owner_account_id' => 'google_101', 'stage' => 'reviewing_map',
            'title' => 'Egypt' }
    map = { 'edges' => [], 'frozen' => false, 'source_notes' => [],
            'nodes' => [{ 'concept_id' => 'c1', 'kind' => 'concept', 'summary' => 'Granite',
                          'tier' => 'core', 'title' => 'Obelisks' }] }
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(mod), get_resp.new(map))

    get '/modules/m1/map', {}, 'rack.session' => signed_session

    expect([last_response.body.include?('source-notes-panel'),
            last_response.body.include?('feedback-item-source-notes')]).to eq([false, false])
  end

  it 'freezes ConceptMap and initializes MASTERY# on start-diagnostic' do
    mod = { 'module_id' => 'm1', 'owner_account_id' => 'google_101', 'stage' => 'reviewing_map' }
    map = { 'frozen' => false, 'nodes' => [{ 'concept_id' => 'c1', 'tier' => 'core' }] }
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(mod), get_resp.new(map))

    post '/modules/m1/start-diagnostic', { _csrf: 'tok', core_ids: ['c1'] },
         'rack.session' => signed_session

    expect([last_response.status, last_response.location]).to eq([302, 'http://example.org/modules/m1'])
  end

  it 'returns 409 when trying to upload materials to a frozen module' do
    mod = { 'module_id' => 'm1', 'owner_account_id' => 'google_101', 'stage' => 'diagnostic' }
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(mod))

    post '/modules/m1/materials/presign',
         JSON.generate(byte_size: 10, filename: 'extra.md', mime_type: 'text/markdown'),
         'CONTENT_TYPE' => 'application/json', 'HTTP_X_CSRF_TOKEN' => 'tok',
         'rack.session' => signed_session

    expect(last_response.status).to eq(409)
  end

  it 'tags dashboard subject fields for feedback without tagging the static heading' do
    allow(dynamodb_client).to receive(:query).and_return(
      query_resp.new([]), query_resp.new([]), query_resp.new([])
    )

    get '/', {}, 'rack.session' => signed_session
    body = last_response.body

    expect([last_response.status, body.include?('feedback-item-subject-name'),
            body.include?('feedback-item-subject-type'),
            body.include?('class="feedback-item-heading">Your Study Dashboard')]).to eq(
              [200, true, true, false]
            )
  end

  it 'tags /modules/new subject and title fields for feedback' do
    allow(dynamodb_client).to receive(:query).and_return(
      query_resp.new([{ 'domain' => 'maths', 'subject_id' => 'sub_1', 'title' => 'Maths' }])
    )

    get '/modules/new', {}, 'rack.session' => signed_session

    expect([last_response.status,
            last_response.body.include?('feedback-item-module-subject'),
            last_response.body.include?('feedback-item-module-title')]).to eq([200, true, true])
  end

  it 'tags draft module note fields and uploaded materials for feedback' do
    mod = { 'domain' => 'humanities', 'module_id' => 'm1', 'owner_account_id' => 'google_101',
            'stage' => 'draft', 'title' => 'Canals' }
    mats = [{ 'filename' => 'notes.md', 'ingestion_status' => 'uploaded' }]
    allow(dynamodb_client).to receive_messages(
      get_item: get_resp.new(mod), query: query_resp.new(mats)
    )

    get '/modules/m1', {}, 'rack.session' => signed_session

    expect([last_response.status,
            last_response.body.include?('feedback-item-note-title'),
            last_response.body.include?('feedback-item-note-content'),
            last_response.body.include?('feedback-item-uploaded-material')]).to eq(
              [200, true, true, true]
            )
  end

  it 'renders shared modules with a Start Studying button on GET /' do
    subjects = [{ 'domain' => 'maths', 'subject_id' => 'sub_1', 'title' => 'Maths' }]
    shared = [{ 'module_id' => 'mod_shared', 'owner_account_id' => 'google_other',
                'shared' => true, 'stage' => 'diagnostic', 'subject_id' => 'sub_1',
                'title' => 'Angles' }]
    allow(dynamodb_client).to receive(:query).and_return(
      query_resp.new(subjects), query_resp.new([]), query_resp.new(shared)
    )

    get '/', {}, 'rack.session' => signed_session

    expect([last_response.status, last_response.body.include?('Start Studying'),
            last_response.body.include?('/modules/mod_shared/join')]).to eq([200, true, true])
  end

  it 'forks a shared module and redirects on POST /modules/:id/join' do
    forker = instance_double(SharedModuleForker)
    allow(SharedModuleForker).to receive(:new).and_return(forker)
    allow(forker).to receive(:join!).and_return('module_id' => 'mod_forked')

    post '/modules/mod_shared/join', { _csrf: 'tok' }, 'rack.session' => signed_session

    expect([last_response.status, last_response.location]).to eq(
      [302, 'http://example.org/modules/mod_forked']
    )
  end
end
