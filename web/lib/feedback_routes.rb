# frozen_string_literal: true

module FeedbackRoutes
  module Helpers
    def parse_json_payload
      return params unless request.content_type.to_s.include?('application/json')

      parsed = read_json_body
      raise FeedbackReport::ValidationError, 'Invalid feedback payload.' unless parsed.is_a?(Hash)

      parsed
    rescue JSON::ParserError
      raise FeedbackReport::ValidationError, 'Invalid feedback payload.'
    end

    def read_json_body
      request.body.rewind
      raw_body = request.body.read.to_s
      raw_body.empty? ? {} : JSON.parse(raw_body)
    end

    def submit_feedback_report!(payload)
      FeedbackReport.new(store: app_store).submit!(
        account_id: current_account_id, client_ip: request.ip,
        message: payload['message'], screen_context: payload['screenContext'],
        student_tag: current_student_tag
      )
    end

    def handle_feedback_post
      payload = parse_json_payload
      json_halt(400, error: 'Unable to submit feedback.', ok: false) if honeypot_filled?(payload)

      submit_feedback_report!(payload)
      content_type :json
      status 201
      JSON.generate(ok: true)
    rescue FeedbackReport::ValidationError => e
      json_halt 400, error: e.message, ok: false
    rescue FeedbackReport::RateLimitError => e
      json_halt 429, error: e.message, ok: false
    end

    def honeypot_filled?(payload)
      !payload['website'].to_s.strip.empty?
    end

    def render_error_page(page_title, heading, message)
      @page_title = page_title
      @error_title = heading
      @error_message = message
      erb :error, layout: :layout
    end
  end

  def self.registered(app)
    app.helpers Helpers
    app.post('/feedback') { handle_feedback_post }
    register_error_handlers(app)
  end

  def self.register_error_handlers(app)
    app.not_found do
      return json_halt(404, error: 'Page not found.', ok: false) if json_request?

      render_error_page('Page Not Found — Subject Tutor', 'Page not found',
                        'We could not find that page.')
    end

    app.error do
      return json_halt(500, error: 'Unexpected server error.', ok: false) if json_request?

      render_error_page('Error — Subject Tutor', 'Something went wrong',
                        'Something went wrong on our side. Please try again.')
    end
  end
end
