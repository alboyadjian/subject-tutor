# frozen_string_literal: true

# View helpers for `views/study/turn_card.erb`, shared by the Diagnostic and
# Gap-filling phases.
module StudyViewHelpers
  SUBSTAGE_LABELS = {
    'practice' => 'Practice', 'readiness_check' => 'Readiness check',
    'terminology' => 'Key terms', 'worked_example' => 'Worked example'
  }.freeze
  HINT_LABELS = ['Give me a hint', 'Show the worked solution'].freeze

  # Returns the progress line above the module title.
  #
  # Examples:
  #   turn_breadcrumb({ 'phase' => 'diagnostic', 'step_number' => 2,
  #                     'estimated_total' => 6 }, {})
  #   # => 'Diagnostic · Step 2 of ~6'
  #   turn_breadcrumb({ 'phase' => 'gap_filling', 'node_index' => 1, 'node_total' => 3 },
  #                   { 'concept_title' => 'Ratios', 'substage' => 'practice' })
  #   # => 'Gap-filling · Topic 1 of 3: Ratios · Practice'
  def turn_breadcrumb(session, turn)
    return diagnostic_breadcrumb(session) unless session['phase'] == 'gap_filling'

    "Gap-filling · Topic #{session['node_index']} of #{session['node_total']}: " \
      "#{turn['concept_title']} · #{SUBSTAGE_LABELS.fetch(turn['substage'], '')}"
  end

  # Returns the progress bar width as a whole percentage, capped at 100.
  def turn_progress_pct(session)
    done, total = if session['phase'] == 'gap_filling'
                    [session['node_index'].to_i, session['node_total'].to_i]
                  else
                    [session['step_number'].to_i, session['estimated_total'].to_i]
                  end
    [(done.to_f / [total, done, 1].max * 100).round, 100].min
  end

  # Returns true when the turn takes a final answer graded by `Maths::Verifier`,
  # which gets the working box and the maths input widget.
  def maths_answer_turn?(turn)
    turn['turn_kind'] == 'maths_problem' || !turn['problem_expression'].to_s.empty?
  end

  # Returns the label for the next hint, or nil when none are left.
  def next_hint_label(turn)
    HINT_LABELS[turn['hints_used'].to_i]
  end

  private def diagnostic_breadcrumb(session)
    step = session['step_number'].to_i
    "Diagnostic · Step #{step} of ~#{[session['estimated_total'].to_i, step].max}"
  end
end
