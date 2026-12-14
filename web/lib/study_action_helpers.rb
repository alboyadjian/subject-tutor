# frozen_string_literal: true

require_relative 'markdown'
require_relative 'study/gap_filling'
require_relative 'study_route_support'
require_relative 'study_view_helpers'

# Route handlers for the Gap-filling-only Turn Card actions: "Give me a hint"
# and "Got it →" on teach cards.
module StudyActionHelpers
  # Returns the next hint as JSON, or redirects back to the Turn Card for a
  # plain form post.
  def handle_study_hint
    require_signed_in!
    mod = load_owned_module!(params['id'])
    res = gap_filling_service!(mod).hint!(mod:, account_id: current_account_id)
    return redirect(study_path(mod)) unless json_request?

    hint_json(res)
  rescue Study::ConflictError => e
    json_or_redirect_error(409, mod, e.message)
  rescue LLM::RateLimitError, UsageLimiter::QuotaExceededError => e
    handle_study_rate_limit(e)
  end

  def handle_study_acknowledge
    require_signed_in!
    mod = load_owned_module!(params['id'])
    res = gap_filling_service!(mod).acknowledge!(mod:, account_id: current_account_id)
    redirect continue_redirect_url(mod, res[:finished])
  rescue Study::ConflictError => e
    json_or_redirect_error(409, mod, e.message)
  rescue LLM::RateLimitError, UsageLimiter::QuotaExceededError => e
    handle_study_rate_limit(e, html_only: true)
  end

  # `next_label` is the button text for the following hint, or nil once the
  # worked solution has been shown.
  private def hint_json(res)
    json_response(hint_html: Markdown.render(res[:hint]['markdown']),
                  hints_remaining: res[:hints_remaining],
                  next_label: StudyViewHelpers::HINT_LABELS[res[:hint]['level']], ok: true)
  end

  private def gap_filling_service!(mod)
    service = study_service!(mod)
    return service if service.is_a?(Study::GapFilling)

    raise Study::ConflictError, 'Hints and teach cards are only part of Gap-filling.'
  end
end
