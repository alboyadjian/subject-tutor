/**
 * Posts a student's Turn Card response to /modules/:id/study/respond.
 * @param {object} options Request parameters.
 * @param {string} options.csrfToken Session CSRF token.
 * @param {function(string, object): Promise<Response>} options.fetchFn Fetch implementation.
 * @param {boolean} options.notSure Whether "I'm not sure yet" was clicked.
 * @param {string} options.respondUrl Target POST endpoint URL.
 * @param {string} options.studentAnswer Student's answer text.
 * @param {string} options.studentWorking Optional maths working text.
 * @return {Promise<object>} Parsed JSON evaluation payload.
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
 * Renders KaTeX math inside a newly injected tutor reply container if available.
 * @param {Element} container Target DOM element.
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
 * Applies the evaluated tutor reply to the Turn Card DOM and reveals Continue.
 * @param {Element} cardEl Turn card root element.
 * @param {object} data Response JSON payload from submitTurnResponse.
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
 * Wires inline submit and "I'm not sure yet" handlers onto a Turn Card.
 * @param {?Element} cardEl Turn card element.
 * @param {object=} options Optional injected dependencies for testing.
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
        errorEl.textContent = 'Please enter an answer or choose "I\'m not sure yet".';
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
}

/**
 * Wires click-to-zoom lightbox behavior for visual source figures.
 * @param {?Document} rootDocument Document to scan.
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
