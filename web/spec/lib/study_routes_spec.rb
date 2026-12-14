# frozen_string_literal: true

require 'spec_helper'

RSpec.describe StudyRoutes do
  let(:dynamodb_client) { instance_spy(Aws::DynamoDB::Client) }
  let(:s3_client) { Aws::S3::Client.new(stub_responses: true) }
  # rubocop:disable Naming/VariableNumber
  let(:store) { Store.new(dynamodb: dynamodb_client, s3: s3_client, table_name: 'st-test') }
  # rubocop:enable Naming/VariableNumber
  let(:get_resp) { Struct.new(:item) }
  let(:signed_session) do
    { 'account_id' => 'google_101', 'csrf_token' => 'tok',
      'display_name' => 'Student A', 'student_tag' => 'SA' }
  end
  let(:diag_mod) do
    { 'domain' => 'maths', 'module_id' => 'm1', 'owner_account_id' => 'google_101',
      'stage' => 'diagnostic', 'title' => 'Fractions' }
  end
  let(:active_session) do
    {
      'current_turn' => {
        'asset_keys' => ['students/google_101/modules/m1/normalized/mat1/assets/fig.png'],
        'concept_id' => 'c1', 'concept_kind' => 'procedure', 'concept_title' => 'Adding Fractions',
        'problem_expression' => '1/4 + 2/4', 'prompt_markdown' => 'Solve $1/4 + 2/4$',
        'require_mixed' => false, 'status' => 'pending', 'turn_kind' => 'maths_problem'
      },
      'estimated_total' => 3, 'phase' => 'diagnostic', 'queue' => [], 'step_number' => 2
    }
  end

  before do
    App.set :store, store
  end

  after do
    App.set :store, nil
  end

  it 'enforces owner_account_id isolation with 403 on study routes' do
    other_mod = diag_mod.merge('owner_account_id' => 'google_other')
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(other_mod))

    get '/modules/m1/study', {}, 'rack.session' => signed_session

    expect(last_response.status).to eq(403)
  end

  it 'renders Turn Card with all feedback-item-* hooks, maths input widget, and presigned asset' do
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(diag_mod),
                                                            get_resp.new(active_session))

    get '/modules/m1/study', {}, 'rack.session' => signed_session
    hooks = ['feedback-item-module-header', 'feedback-item-concept-node', 'feedback-item-prompt',
             'feedback-item-student-working', 'feedback-item-student-answer',
             'feedback-item-tutor-reply', 'data-math-input-widget',
             'Diagnostic · Step 2 of ~3', 'normalized/mat1/assets/fig.png']

    expect([last_response.status, hooks.all? { |h| last_response.body.include?(h) }]).to eq(
      [200, true]
    )
  end

  it 'handles POST /modules/:id/study/respond via JSON for not_sure' do
    map = { 'nodes' => [{ 'concept_id' => 'c1', 'tier' => 'core' }] }
    allow(dynamodb_client).to receive(:get_item).and_return(
      get_resp.new(diag_mod), get_resp.new(active_session), get_resp.new(map)
    )

    post '/modules/m1/study/respond', JSON.generate(not_sure: true, student_answer: ''),
         'CONTENT_TYPE' => 'application/json', 'HTTP_X_CSRF_TOKEN' => 'tok',
         'rack.session' => signed_session
    body = JSON.parse(last_response.body)

    expect([last_response.status, body['ok'], body['evaluation']['misconception_type']]).to eq(
      [200, true, 'not_sure']
    )
  end

  it 'handles POST /modules/:id/study/continue and redirects to /modules/:id when finished' do
    evaluated = active_session.merge(
      'current_turn' => active_session['current_turn'].merge('status' => 'evaluated')
    )
    map = { 'nodes' => [{ 'concept_id' => 'c1', 'tier' => 'core' }] }
    query_resp = Struct.new(:items)
    allow(dynamodb_client).to receive(:get_item).and_return(
      get_resp.new(diag_mod), get_resp.new(evaluated), get_resp.new(map)
    )
    allow(dynamodb_client).to receive(:query).and_return(
      query_resp.new([{ 'concept_id' => 'c1', 'latest_rating' => 1.0, 'state' => 'secure',
                        'tier' => 'core' }])
    )

    post '/modules/m1/study/continue', { _csrf: 'tok' }, 'rack.session' => signed_session

    expect([last_response.status, last_response.location]).to eq(
      [302, 'http://example.org/modules/m1']
    )
  end

  describe 'Gap-filling stage' do
    let(:gap_mod) { diag_mod.merge('stage' => 'gap_filling') }
    let(:gap_session) do
      { 'current_turn' => { 'concept_id' => 'c1', 'concept_kind' => 'procedure',
                            'concept_title' => 'Adding Fractions', 'hints' => [],
                            'hints_used' => 0, 'prompt_markdown' => 'Work out 1/4 + 1/2.',
                            'problem_expression' => '1/4 + 1/2', 'status' => 'pending',
                            'substage' => 'practice', 'turn_kind' => 'practice' },
        'node_index' => 1, 'node_total' => 2, 'phase' => 'gap_filling', 'step_number' => 3 }
    end
    let(:gap_service) { instance_double(Study::GapFilling) }

    def json_post(path)
      post path, '{}', 'CONTENT_TYPE' => 'application/json', 'HTTP_ACCEPT' => 'application/json',
                       'HTTP_X_CSRF_TOKEN' => 'tok', 'rack.session' => signed_session
    end

    it 'renders the Gap-filling breadcrumb, hint button and hint region' do
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(gap_mod),
                                                              get_resp.new(gap_session))

      get '/modules/m1/study', {}, 'rack.session' => signed_session
      body = CGI.unescapeHTML(last_response.body)

      expect(['Gap-filling · Topic 1 of 2: Adding Fractions · Practice', 'data-hint-btn',
              'feedback-item-tutor-hint'].all? { |text| body.include?(text) }).to be(true)
    end

    it 'renders a teach card with "Got it" and no answer box' do
      teach = gap_session.merge('current_turn' => gap_session['current_turn']
        .merge('substage' => 'terminology', 'turn_kind' => 'teach'))
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(gap_mod),
                                                              get_resp.new(teach))

      get '/modules/m1/study', {}, 'rack.session' => signed_session

      expect([last_response.body.include?('Got it'),
              last_response.body.include?('id="student-answer"')]).to eq([true, false])
    end

    it 'returns the next hint as JSON from POST /study/hint' do
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(gap_mod))
      allow(Study::GapFilling).to receive(:new).and_return(gap_service)
      allow(gap_service).to receive(:is_a?).with(Study::GapFilling).and_return(true)
      allow(gap_service).to receive(:hint!).and_return(
        hint: { 'level' => 1, 'markdown' => 'What must match?' }, hints_remaining: 1
      )

      json_post('/modules/m1/study/hint')

      expect(JSON.parse(last_response.body)).to include(
        'hints_remaining' => 1, 'next_label' => 'Show the worked solution', 'ok' => true
      )
    end

    it 'redirects back to the Turn Card after POST /study/acknowledge' do
      allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(gap_mod))
      allow(Study::GapFilling).to receive(:new).and_return(gap_service)
      allow(gap_service).to receive(:is_a?).with(Study::GapFilling).and_return(true)
      allow(gap_service).to receive(:acknowledge!).and_return(finished: false)

      post '/modules/m1/study/acknowledge', { _csrf: 'tok' }, 'rack.session' => signed_session

      expect(last_response.location).to eq('http://example.org/modules/m1/study')
    end
  end

  it 'returns 409 for a hint request during the Diagnostic' do
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(diag_mod))

    post '/modules/m1/study/hint', '{}', 'CONTENT_TYPE' => 'application/json',
                                         'HTTP_X_CSRF_TOKEN' => 'tok',
                                         'rack.session' => signed_session

    expect(last_response.status).to eq(409)
  end

  it 'returns 429 JSON when UsageLimiter::QuotaExceededError is raised on /study/respond' do
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(diag_mod))
    diag_service = instance_double(Study::Diagnostic)
    allow(Study::Diagnostic).to receive(:new).and_return(diag_service)
    allow(diag_service).to receive(:submit_answer!).and_raise(
      UsageLimiter::QuotaExceededError.new('Daily limit hit.', current: 151, limit: 150,
                                                               metric: :study_turns,
                                                               scope: :student)
    )

    post '/modules/m1/study/respond', JSON.generate(student_answer: '3/4'),
         'CONTENT_TYPE' => 'application/json', 'HTTP_X_CSRF_TOKEN' => 'tok',
         'rack.session' => signed_session

    expect([last_response.status, JSON.parse(last_response.body)['ok']]).to eq([429, false])
  end

  it 'does not render source_excerpt on a maths Turn Card even if persisted on the turn' do
    session = active_session.merge(
      'current_turn' => active_session['current_turn'].merge('source_excerpt' => 'Second problem')
    )
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(diag_mod),
                                                            get_resp.new(session))

    get '/modules/m1/study', {}, 'rack.session' => signed_session

    expect([last_response.status, last_response.body.include?('source-excerpt'),
            last_response.body.include?('Second problem')]).to eq([200, false, false])
  end

  it 'renders source_excerpt on a humanities source_analysis Turn Card' do
    hum_mod = diag_mod.merge('domain' => 'humanities')
    session = active_session.merge(
      'current_turn' => active_session['current_turn'].merge(
        'problem_expression' => nil, 'source_excerpt' => 'Primary source text.',
        'turn_kind' => 'source_analysis'
      )
    )
    allow(dynamodb_client).to receive(:get_item).and_return(get_resp.new(hum_mod),
                                                            get_resp.new(session))

    get '/modules/m1/study', {}, 'rack.session' => signed_session

    expect([last_response.status, last_response.body.include?('class="source-excerpt"'),
            last_response.body.include?('Primary source text.')]).to eq([200, true, true])
  end
end
