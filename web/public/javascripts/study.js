/**
 * Submits a student's Turn Card response as JSON to `respondUrl`.
 *
 * Throws an `Error` carrying the server's `error` message on non-2xx responses.
 *
 * @param {object} options Request parameters.
 * @param {string} options.csrfToken Session CSRF token sent in `X-CSRF-Token`.
 * @param {function(string, object): Promise<Response>} options.fetchFn Fetch implementation.
 * @param {boolean} options.notSure True when the student clicked "I'm not sure yet".
 * @param {string} options.respondUrl Target POST endpoint.
 * @param {string} options.studentAnswer Final answer text (empty string when `notSure`).
 * @param {string} options.studentWorking Optional maths working steps.
 * @return {Promise<object>} Parsed response containing `evaluation` and `continue_url`.
 */
export async function submitTurnResponse({
  csrfToken,
  fetchFn,
  notSure,
  respondUrl,
  studentAnswer,
  studentWorking,
}) {
  const resp = await fetchFn(respondUrl, {
    body: JSON.stringify({
      not_sure: Boolean(notSure),
      student_answer: String(studentAnswer || ''),
      student_working: String(studentWorking || ''),
    }),
    credentials: 'same-origin',
    headers: {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'X-CSRF-Token': csrfToken,
    },
    method: 'POST',
  });
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) {
    throw new Error(data.error || 'Could not submit your answer. Please try again.');
  }
  return data;
}

/**
 * Renders KaTeX math inside a newly injected tutor reply element.
 *
 * Uses `htmlAndMathml` output so `feedback.js` can still extract TeX annotations.
 *
 * @param {Element} container Reply body container.
 * @return {void}
 */
function renderReplyMath(container) {
  if (typeof window !== 'undefined' && typeof window.renderMathInElement === 'function') {
    window.renderMathInElement(container, {
      delimiters: [
        { display: true, left: '$$', right: '$$' },
        { display: false, left: '$', right: '$' },
      ],
      output: 'htmlAndMathml',
      throwOnError: false,
    });
  }
}

/**
 * Locks the answer inputs, hides action buttons, renders `tutor_feedback_html`,
 * reveals `[data-tutor-reply]`, and moves focus to `[data-continue-btn]`.
 *
 * @param {Element} cardEl Turn Card root element.
 * @param {object} data Response payload returned by `submitTurnResponse`.
 * @return {void}
 */
function applyEvaluationToCard(cardEl, data) {
  const answerEl = cardEl.querySelector('#student-answer');
  const workingEl = cardEl.querySelector('#student-working');
  const actionsEl = cardEl.querySelector('[data-turn-actions]');
  const replyEl = cardEl.querySelector('[data-tutor-reply]');
  const replyBody = cardEl.querySelector('[data-tutor-reply-body]');
  const continueBtn = cardEl.querySelector('[data-continue-btn]');

  if (answerEl) {
    answerEl.disabled = true;
  }
  if (workingEl) {
    workingEl.disabled = true;
  }
  if (actionsEl) {
    actionsEl.classList.add('hidden');
  }
  if (replyBody && data.evaluation) {
    replyBody.innerHTML = data.evaluation.tutor_feedback_html || '';
    renderReplyMath(replyBody);
  }
  if (replyEl) {
    replyEl.classList.remove('hidden');
  }
  if (continueBtn && typeof continueBtn.focus === 'function') {
    continueBtn.focus();
  }
}

/**
 * Binds async submit, "I'm not sure yet", and "Give me a hint" handlers onto a
 * Turn Card.
 *
 * Preserves the student's typed text and shows `[data-turn-error]` when the
 * server returns an error. No-ops when `cardEl`, `[data-turn-form]`, or `fetchFn`
 * is missing.
 *
 * @param {?Element} cardEl Turn Card root element.
 * @param {object=} options Dependency overrides for tests.
 * @param {function(string, object): Promise<Response>=} options.fetchFn Fetch implementation.
 * @return {void}
 */
export function initTurnCard(cardEl, options = {}) {
  if (!cardEl) {
    return;
  }

  const fetchFn = options.fetchFn ||
    (typeof window !== 'undefined' && typeof window.fetch === 'function' ?
      window.fetch.bind(window) :
      null);
  const form = cardEl.querySelector('[data-turn-form]');
  const notSureBtn = cardEl.querySelector('[data-not-sure-btn]');
  const submitBtn = cardEl.querySelector('[data-submit-btn]');
  const errorEl = cardEl.querySelector('[data-turn-error]');
  if (!form || !fetchFn) {
    return;
  }

  const runSubmit = async (notSure) => {
    const answerEl = cardEl.querySelector('#student-answer');
    const workingEl = cardEl.querySelector('#student-working');
    const answer = answerEl ? answerEl.value.trim() : '';
    if (!notSure && !answer) {
      if (errorEl) {
        errorEl.textContent = notSureBtn ?
          'Please enter an answer or choose "I\'m not sure yet".' :
          'Please enter an answer first.';
        errorEl.classList.remove('hidden');
      }
      return;
    }

    if (errorEl) {
      errorEl.classList.add('hidden');
    }
    if (submitBtn) {
      submitBtn.disabled = true;
    }
    if (notSureBtn) {
      notSureBtn.disabled = true;
    }

    try {
      const data = await submitTurnResponse({
        csrfToken: cardEl.dataset.csrf || '',
        fetchFn,
        notSure,
        respondUrl: cardEl.dataset.respondUrl,
        studentAnswer: answer,
        studentWorking: workingEl ? workingEl.value : '',
      });
      applyEvaluationToCard(cardEl, data);
    } catch (err) {
      if (errorEl) {
        errorEl.textContent = err.message;
        errorEl.classList.remove('hidden');
      }
      if (submitBtn) {
        submitBtn.disabled = false;
      }
      if (notSureBtn) {
        notSureBtn.disabled = false;
      }
    }
  };

  form.addEventListener('submit', (event) => {
    event.preventDefault();
    runSubmit(false);
  });

  if (notSureBtn) {
    notSureBtn.addEventListener('click', () => runSubmit(true));
  }

  initHintButton(cardEl, fetchFn, errorEl);
}

/**
 * Requests the next Gap-filling hint for the active practice turn.
 *
 * Throws an `Error` carrying the server's `error` message on non-2xx responses,
 * including when no hints are left.
 *
 * @param {object} options Request parameters.
 * @param {string} options.csrfToken Session CSRF token sent in `X-CSRF-Token`.
 * @param {function(string, object): Promise<Response>} options.fetchFn Fetch implementation.
 * @param {string} options.hintUrl Target POST endpoint.
 * @return {Promise<object>} Parsed response with `hint_html`, `hints_remaining`, and
 *   `next_label` (null once the worked solution has been shown).
 */
export async function requestHint({ csrfToken, fetchFn, hintUrl }) {
  const resp = await fetchFn(hintUrl, {
    credentials: 'same-origin',
    headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrfToken },
    method: 'POST',
  });
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) {
    throw new Error(data.error || 'Could not load a hint. Please try again.');
  }
  return data;
}

/**
 * Binds `[data-hint-btn]` so each click appends the next hint to `[data-hints]`,
 * relabels the button for the worked solution, and removes it once none are left.
 * No-ops when the card has no hint button.
 *
 * @param {Element} cardEl Turn Card root element carrying `data-hint-url`.
 * @param {function(string, object): Promise<Response>} fetchFn Fetch implementation.
 * @param {?Element} errorEl Inline error element shown when a request fails.
 * @return {void}
 */
function initHintButton(cardEl, fetchFn, errorEl) {
  const hintBtn = cardEl.querySelector('[data-hint-btn]');
  const hintsEl = cardEl.querySelector('[data-hints]');
  if (!hintBtn || !hintsEl) {
    return;
  }

  hintBtn.addEventListener('click', async () => {
    hintBtn.disabled = true;
    try {
      const data = await requestHint({
        csrfToken: cardEl.dataset.csrf || '',
        fetchFn,
        hintUrl: cardEl.dataset.hintUrl,
      });
      const hintEl = document.createElement('div');
      hintEl.className = 'tutor-hint';
      hintEl.innerHTML = data.hint_html || '';
      hintsEl.appendChild(hintEl);
      hintsEl.classList.remove('hidden');
      renderReplyMath(hintEl);
      if (data.next_label) {
        hintBtn.textContent = data.next_label;
        hintBtn.disabled = false;
      } else {
        hintBtn.remove();
      }
    } catch (err) {
      hintBtn.disabled = false;
      if (errorEl) {
        errorEl.textContent = err.message;
        errorEl.classList.remove('hidden');
      }
    }
  });
}

/**
 * Connects `[data-lightbox-src]` figure buttons to `[data-figure-lightbox]`.
 * No-ops when `rootDocument` or the `<dialog>` elements are absent.
 *
 * @param {?Document} rootDocument Document to scan; defaults to global `document`.
 * @return {void}
 */
export function initFigureLightbox(
  rootDocument = typeof document !== 'undefined' ? document : null
) {
  if (!rootDocument || typeof rootDocument.querySelector !== 'function') {
    return;
  }

  const dialog = rootDocument.querySelector('[data-figure-lightbox]');
  const dialogImg = rootDocument.querySelector('[data-lightbox-img]');
  const closeBtn = rootDocument.querySelector('[data-lightbox-close]');
  if (!dialog || !dialogImg) {
    return;
  }

  const triggers = Array.from(rootDocument.querySelectorAll('[data-lightbox-src]'));
  triggers.forEach((btn) => {
    btn.addEventListener('click', () => {
      dialogImg.src = btn.dataset.lightboxSrc;
      if (typeof dialog.showModal === 'function') {
        dialog.showModal();
      }
    });
  });

  if (closeBtn) {
    closeBtn.addEventListener('click', () => {
      if (typeof dialog.close === 'function') {
        dialog.close();
      }
    });
  }
}

if (typeof document !== 'undefined') {
  const boot = () => {
    initTurnCard(document.querySelector('[data-turn-card]'));
    initFigureLightbox(document);
  };
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }
}
