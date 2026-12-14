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
end
