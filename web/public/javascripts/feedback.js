export const CONSENT_STORAGE_KEY = 'st_feedback_include_context';
// Intentionally lacks the `feedback-item-` prefix so highlighting never alters collectScreenItems.
export const HIGHLIGHT_CLASS = 'feedback-context-highlight';
export const MAX_CONTEXT_BYTES = 32 * 1024;
export const MAX_MESSAGE_LENGTH = 2000;
export const TRUNCATED_SUFFIX = ' [truncated]';
const TIGHT_TRUNCATED_SUFFIX = '[truncated]';
const FEEDBACK_ITEM_PATTERN = /^feedback-item-([a-zA-Z0-9_-]+)$/;
const FORM_CONTROL_SELECTOR = 'input, textarea, select';

const utf8Encoder = new TextEncoder();

/**
 * Computes the UTF-8 byte length of a string.
 * @param {string} value Input string.
 * @return {number} UTF-8 byte length.
 */
function utf8Bytes(value) {
  return utf8Encoder.encode(value).length;
}

/**
 * Reads the persisted Screen context consent preference from `storage`.
 * Defaults to `true` when unset, or when `storage` is null or throws.
 *
 * @param {?Storage} storage Browser storage object (`localStorage`).
 * @return {boolean} Whether Screen context sharing is enabled.
 */
export function readConsentPreference(storage) {
  if (!storage) {
    return true;
  }

  try {
    return storage.getItem(CONSENT_STORAGE_KEY) !== 'false';
  } catch {
    return true;
  }
}

/**
 * Persists the Screen context consent preference to `storage`, ignoring
 * quota or private-browsing errors. No-ops when `storage` is null.
 *
 * @param {?Storage} storage Browser storage object (`localStorage`).
 * @param {boolean} checked Current consent checkbox state.
 * @return {void}
 */
export function writeConsentPreference(storage, checked) {
  if (!storage) {
    return;
  }

  try {
    storage.setItem(CONSENT_STORAGE_KEY, checked ? 'true' : 'false');
  } catch {
    // Ignore storage quota or private-browsing errors.
  }
}

/**
 * Checks whether a DOM element is a password field or inside a redacted subtree.
 * @param {Element} element DOM element to check.
 * @return {boolean} True when the element must be excluded from collection.
 */
function isRedactedElement(element) {
  if (!element || typeof element.matches !== 'function') {
    return false;
  }

  if (element.matches('input[type="password"]')) {
    return true;
  }

  return Boolean(element.closest('[data-feedback-redact]'));
}

/**
 * Extracts the live value from a form control element.
 * @param {Element} control Form control element.
 * @return {string} Live control state string.
 */
function extractControlValue(control) {
  const tagName = (control.tagName || '').toUpperCase();
  if (tagName === 'SELECT') {
    const selected = control.selectedOptions ?
      Array.from(control.selectedOptions) :
      [];
    if (selected.length > 0) {
      return selected
        .map((opt) => (opt.textContent || opt.value || '').trim())
        .filter(Boolean)
        .join(', ');
    }
    if (Array.isArray(control.options) && typeof control.selectedIndex === 'number') {
      const active = control.options[control.selectedIndex];
      if (active) {
        return (active.textContent || active.value || '').trim();
      }
    }
    return String(control.value || '').trim();
  }

  if (tagName === 'INPUT') {
    const inputType = String(control.type || '').toLowerCase();
    if (inputType === 'checkbox' || inputType === 'radio') {
      if (!control.checked) {
        return 'unchecked';
      }
      const val = String(control.value || '').trim();
      return val && val !== 'on' ? `checked: ${val}` : 'checked';
    }
  }

  return String(control.value ?? '').trim();
}

/**
 * Replaces cloned form controls with their live values from `original`.
 *
 * Reads `original` because `cloneNode(true)` resets live `.value` and checked
 * state on inputs and textareas. Removes password and `[data-feedback-redact]`
 * controls instead of extracting them.
 *
 * @param {Element} original Live DOM element.
 * @param {Element} clone Cloned DOM subtree to mutate in place.
 * @param {Document} ownerDoc Owner document used to create text nodes.
 * @return {void}
 */
function syncClonedControls(original, clone, ownerDoc) {
  const liveControls = Array.from(original.querySelectorAll(FORM_CONTROL_SELECTOR));
  const clonedControls = Array.from(clone.querySelectorAll(FORM_CONTROL_SELECTOR));

  liveControls.forEach((liveControl, index) => {
    const clonedControl = clonedControls[index];
    if (!clonedControl) {
      return;
    }

    if (isRedactedElement(liveControl)) {
      clonedControl.remove();
      return;
    }

    const valueText = extractControlValue(liveControl);
    clonedControl.replaceWith(ownerDoc.createTextNode(valueText ? ` ${valueText} ` : ' '));
  });
}

/**
 * Replaces rendered KaTeX nodes with their TeX annotation source.
 * @param {Element} clone Cloned DOM element.
 * @param {Document} ownerDoc Owner document for creating text nodes.
 * @return {void}
 */
function replaceKatexAnnotations(clone, ownerDoc) {
  const katexNodes = Array.from(clone.querySelectorAll('.katex'));
  katexNodes.forEach((node) => {
    const annotation = node.querySelector('annotation[encoding="application/x-tex"]');
    if (annotation) {
      const tex = (annotation.textContent || '').trim();
      node.replaceWith(ownerDoc.createTextNode(tex));
    }
  });
}

/**
 * Extracts normalized text from a single `.feedback-item-<key>` element.
 * @param {Element} element Tagged DOM element.
 * @param {Document} ownerDoc Owner document.
 * @return {string} Extracted text string.
 */
function extractElementText(element, ownerDoc) {
  const tagName = (element.tagName || '').toUpperCase();
  if (tagName === 'INPUT' || tagName === 'TEXTAREA' || tagName === 'SELECT') {
    return extractControlValue(element);
  }

  const clone = element.cloneNode(true);
  syncClonedControls(element, clone, ownerDoc);

  const redactedNodes = Array.from(
    clone.querySelectorAll('input[type="password"], [data-feedback-redact]')
  );
  redactedNodes.forEach((node) => node.remove());

  replaceKatexAnnotations(clone, ownerDoc);
  return String(clone.textContent || '').replace(/\s+/g, ' ').trim();
}

/**
 * Returns non-redacted elements on the page with a `.feedback-item-<key>` class.
 * @param {?Document} rootDocument Document to scan.
 * @return {Array<Element>} Capturable screen elements in document order.
 */
export function findCapturableElements(rootDocument) {
  if (!rootDocument || typeof rootDocument.querySelectorAll !== 'function') {
    return [];
  }

  const taggedElements = Array.from(rootDocument.querySelectorAll('[class*="feedback-item-"]'));
  return taggedElements.filter((element) => {
    if (isRedactedElement(element)) {
      return false;
    }

    return Array.from(element.classList || []).some((className) => {
      return FEEDBACK_ITEM_PATTERN.test(className);
    });
  });
}

/**
 * Adds or removes the live highlight class on capturable `.feedback-item-*` elements.
 * @param {?Document} rootDocument Document to update.
 * @param {boolean} active Whether highlights should be shown.
 * @return {void}
 */
export function setScreenContextHighlight(rootDocument, active) {
  if (!rootDocument || typeof rootDocument.querySelectorAll !== 'function') {
    return;
  }

  if (!active) {
    const highlighted = Array.from(rootDocument.querySelectorAll(`.${HIGHLIGHT_CLASS}`));
    highlighted.forEach((element) => {
      if (element.classList && typeof element.classList.remove === 'function') {
        element.classList.remove(HIGHLIGHT_CLASS);
      }
    });
    return;
  }

  findCapturableElements(rootDocument).forEach((element) => {
    if (element.classList && typeof element.classList.add === 'function') {
      element.classList.add(HIGHLIGHT_CLASS);
    }
  });
}

/**
 * Extracts text from all non-redacted `.feedback-item-<key>` elements in
 * document order.
 *
 * @example
 * // Single <p class="feedback-item-prompt">Explain osmosis.</p>:
 * collectScreenItems(doc) // => { prompt: 'Explain osmosis.' }
 * @example
 * // Two .feedback-item-step elements:
 * collectScreenItems(doc) // => { step: ['First step', 'Second step'] }
 *
 * @param {?Document} rootDocument Document to scan; returns `{}` when null.
 * @return {{[key: string]: (string|Array<string>)}} Map of item keys to text or ordered arrays.
 */
export function collectScreenItems(rootDocument) {
  const items = {};
  findCapturableElements(rootDocument).forEach((element) => {
    const keys = Array.from(element.classList || [])
      .map((className) => {
        const match = className.match(FEEDBACK_ITEM_PATTERN);
        return match ? match[1] : null;
      })
      .filter(Boolean);

    const text = extractElementText(element, rootDocument);
    keys.forEach((key) => {
      if (!(key in items)) {
        items[key] = text;
      } else if (Array.isArray(items[key])) {
        items[key].push(text);
      } else {
        items[key] = [items[key], text];
      }
    });
  });

  return items;
}

/**
 * Finds the longest string entry inside `items` for byte-budget truncation.
 * @param {{[key: string]: (string|Array<string>)}} items Screen context items.
 * @return {?{container: object, keyOrIndex: (string | number), text: string}} Target entry.
 */
function findLongestItemEntry(items) {
  let best = null;
  let bestBytes = 0;

  Object.keys(items).forEach((key) => {
    const value = items[key];
    const candidates = Array.isArray(value) ?
      value.map((entry, idx) => ({ container: value, keyOrIndex: idx, text: entry })) :
      [{ container: items, keyOrIndex: key, text: value }];

    candidates.forEach((candidate) => {
      const size = utf8Bytes(String(candidate.text || ''));
      if (size > bestBytes) {
        best = candidate;
        bestBytes = size;
      }
    });
  });

  return best;
}

/**
 * Truncates a string on Unicode code-point boundaries to shed `excessBytes`.
 * @param {string} text Original string.
 * @param {number} excessBytes Number of bytes to remove.
 * @return {string} Truncated string with `[truncated]` suffix.
 */
function truncateTextByBytes(text, excessBytes) {
  const currentBytes = utf8Bytes(text);
  const suffix = currentBytes > utf8Bytes(TRUNCATED_SUFFIX) + 8 ?
    TRUNCATED_SUFFIX :
    TIGHT_TRUNCATED_SUFFIX;
  const targetBytes = Math.max(currentBytes - excessBytes - utf8Bytes(suffix), 0);

  if (targetBytes === 0 && currentBytes <= utf8Bytes(suffix)) {
    return '';
  }

  let acc = '';
  let accBytes = 0;
  for (const ch of Array.from(text)) {
    const chBytes = utf8Bytes(ch);
    if (accBytes + chBytes > targetBytes) {
      break;
    }
    acc += ch;
    accBytes += chBytes;
  }

  return `${acc}${suffix}`;
}

/**
 * Shrinks the longest `items` string entries on Unicode code-point boundaries
 * until `JSON.stringify(context)` fits within `maxBytes`.
 *
 * @example
 * truncateScreenContext({ items: { passage: 'aaaa...' }}, 60)
 * // => { items: { passage: 'a... [truncated]' } }
 *
 * @param {object} context Screen context object containing an `items` map.
 * @param {number=} maxBytes Maximum serialized JSON byte size; defaults to `32768`.
 * @return {object} Cloned context object fitting within `maxBytes`.
 */
export function truncateScreenContext(context, maxBytes = MAX_CONTEXT_BYTES) {
  const cloned = {
    ...context,
    items: Object.fromEntries(
      Object.entries(context.items || {}).map(([key, value]) => [
        key,
        Array.isArray(value) ? [...value] : value,
      ])
    ),
  };

  let currentBytes = utf8Bytes(JSON.stringify(cloned));
  while (currentBytes > maxBytes) {
    const longest = findLongestItemEntry(cloned.items);
    if (!longest || !longest.text) {
      break;
    }

    const excess = currentBytes - maxBytes;
    const shrunk = truncateTextByBytes(longest.text, excess);
    if (shrunk === longest.text) {
      break;
    }

    longest.container[longest.keyOrIndex] = shrunk;
    currentBytes = utf8Bytes(JSON.stringify(cloned));
  }

  return cloned;
}

/**
 * Builds the full Screen context payload from DOM and viewport state.
 * @param {object=} options Collection options.
 * @param {string=} options.appVersion Application version string.
 * @param {Location=} options.locationObj Window location object.
 * @param {number=} options.maxBytes Maximum serialized JSON byte cap.
 * @param {Document=} options.rootDocument Document to scan.
 * @param {Window=} options.windowObj Window object for viewport size.
 * @return {object} Serialized-ready Screen context object.
 */
export function buildScreenContext({
  appVersion = 'dev',
  locationObj = typeof window !== 'undefined' ? window.location : null,
  maxBytes = MAX_CONTEXT_BYTES,
  rootDocument = typeof document !== 'undefined' ? document : null,
  windowObj = typeof window !== 'undefined' ? window : null,
} = {}) {
  const path = locationObj && locationObj.pathname ? locationObj.pathname : '/';
  const viewport = {
    height: windowObj && Number.isFinite(windowObj.innerHeight) ? windowObj.innerHeight : 0,
    width: windowObj && Number.isFinite(windowObj.innerWidth) ? windowObj.innerWidth : 0,
  };

  return truncateScreenContext(
    {
      appVersion,
      items: collectScreenItems(rootDocument),
      path,
      viewport,
    },
    maxBytes
  );
}

/**
 * Builds the `POST /feedback` request body, omitting `screenContext` whenever
 * `includeContext` is false so no path, version, or viewport metadata is sent.
 *
 * @example
 * buildFeedbackPayload({ csrfToken: 't', includeContext: false, message: 'Bug' })
 * // => { _csrf: 't', message: 'Bug', website: '' }
 *
 * @param {object} options Payload options.
 * @param {string} options.csrfToken Session CSRF token.
 * @param {string=} options.honeypot Honeypot field value; empty for real submissions.
 * @param {boolean} options.includeContext Consent state; false omits `screenContext`.
 * @param {string} options.message Trimmed student feedback text.
 * @param {function(): object} options.screenContextProvider Lazy builder called only
 *   when `includeContext` is true.
 * @return {object} Request payload ready for `JSON.stringify`.
 */
export function buildFeedbackPayload({
  csrfToken,
  honeypot = '',
  includeContext,
  message,
  screenContextProvider,
}) {
  const payload = {
    _csrf: csrfToken,
    message: String(message || '').trim(),
    website: String(honeypot || ''),
  };

  if (includeContext && typeof screenContextProvider === 'function') {
    payload.screenContext = screenContextProvider();
  }

  return payload;
}

/**
 * Updates the inline status message on the feedback form.
 * @param {?Element} statusEl Status paragraph element.
 * @param {string} text Message text.
 * @param {string} tone Visual tone ('success' | 'error' | '').
 * @return {void}
 */
function setStatusMessage(statusEl, text, tone) {
  if (!statusEl) {
    return;
  }

  statusEl.textContent = text;
  statusEl.className = tone ?
    `feedback-status feedback-status--${tone}` :
    'feedback-status';
}

/**
 * Wires consent visibility, focus-driven screen highlighting, hover preview
 * when unchecked, and async submission onto the every-screen Feedback report form.
 *
 * Hides `#feedback-consent-group` and `#feedback-context-explainer` and omits
 * `screenContext` on pages with zero non-redacted `.feedback-item-*` elements,
 * without altering `localStorage`.
 *
 * @param {?Element} form Feedback form element; no-ops when null.
 * @param {object=} options Dependency overrides for tests.
 * @return {void}
 */
export function initFeedbackForm(form, options = {}) {
  if (!form) {
    return;
  }

  const storage = 'storage' in options ?
    options.storage :
    (typeof window !== 'undefined' ? window.localStorage : null);
  const fetchFn = options.fetchFn ||
    (typeof window !== 'undefined' && typeof window.fetch === 'function' ?
      window.fetch.bind(window) :
      null);
  const rootDocument = options.rootDocument ||
    (typeof document !== 'undefined' ? document : null);
  const windowObj = options.windowObj ||
    (typeof window !== 'undefined' ? window : null);

  const textarea = form.querySelector('#feedback-message');
  const consentGroup = form.querySelector('#feedback-consent-group');
  const checkbox = form.querySelector('#feedback-include-context');
  const consentTarget = form.querySelector('.feedback-consent') || checkbox;
  const explainer = form.querySelector('#feedback-context-explainer');
  const csrfInput = form.querySelector('input[name="_csrf"]');
  const honeypotInput = form.querySelector('input[name="website"]');
  const submitButton = form.querySelector('button[type="submit"]');
  const statusEl = form.querySelector('#feedback-status');

  const hasCapturableItems = () => findCapturableElements(rootDocument).length > 0;
  let textareaFocused = Boolean(
    textarea && rootDocument && rootDocument.activeElement === textarea
  );
  let consentHovered = false;

  const syncContextUi = () => {
    const capturable = hasCapturableItems();
    if (consentGroup) {
      consentGroup.hidden = !capturable;
    }

    const checked = checkbox ? Boolean(checkbox.checked) : true;
    const showExplainer = capturable && (checked || consentHovered);
    const showHighlight = capturable && (
      (checked && textareaFocused) || (!checked && consentHovered)
    );

    if (explainer) {
      explainer.hidden = !showExplainer;
    }
    setScreenContextHighlight(rootDocument, showHighlight);
  };

  if (checkbox) {
    checkbox.checked = readConsentPreference(storage);
    checkbox.addEventListener('change', () => {
      writeConsentPreference(storage, Boolean(checkbox.checked));
      consentHovered = false;
      syncContextUi();
    });
  }

  if (textarea) {
    textarea.addEventListener('focus', () => {
      textareaFocused = true;
      syncContextUi();
    });
    textarea.addEventListener('blur', () => {
      textareaFocused = false;
      syncContextUi();
    });
  }

  if (consentTarget) {
    consentTarget.addEventListener('mouseenter', () => {
      consentHovered = true;
      syncContextUi();
    });
    consentTarget.addEventListener('mouseleave', () => {
      consentHovered = false;
      syncContextUi();
    });
  }

  syncContextUi();

  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    consentHovered = false;
    syncContextUi();
    const rawMessage = textarea ? textarea.value : '';
    const trimmed = String(rawMessage || '').trim();

    if (!trimmed) {
      setStatusMessage(statusEl, 'Please enter a message before sending.', 'error');
      return;
    }

    if (trimmed.length > MAX_MESSAGE_LENGTH) {
      setStatusMessage(
        statusEl,
        `Please keep your feedback under ${MAX_MESSAGE_LENGTH} characters.`,
        'error'
      );
      return;
    }

    if (!fetchFn) {
      return;
    }

    const includeContext = hasCapturableItems() && (checkbox ? Boolean(checkbox.checked) : true);
    const csrfToken = csrfInput ? String(csrfInput.value || '') : '';
    const appVersion = form.dataset && form.dataset.appVersion ? form.dataset.appVersion : 'dev';

    const payload = buildFeedbackPayload({
      csrfToken,
      honeypot: honeypotInput ? honeypotInput.value : '',
      includeContext,
      message: trimmed,
      screenContextProvider: () => buildScreenContext({
        appVersion,
        locationObj: options.locationObj || (windowObj ? windowObj.location : null),
        rootDocument,
        windowObj,
      }),
    });

    if (submitButton) {
      submitButton.disabled = true;
    }
    setStatusMessage(statusEl, 'Sending...', '');

    try {
      const response = await fetchFn(form.getAttribute('action') || '/feedback', {
        body: JSON.stringify(payload),
        credentials: 'same-origin',
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'X-CSRF-Token': csrfToken,
        },
        method: 'POST',
      });

      const body = await response.json().catch(() => ({}));
      if (!response.ok) {
        setStatusMessage(
          statusEl,
          body.error || 'Could not send feedback right now. Please try again.',
          'error'
        );
        return;
      }

      if (textarea) {
        textarea.value = '';
      }
      setStatusMessage(statusEl, 'Thanks! Your feedback report was sent.', 'success');
    } catch {
      setStatusMessage(statusEl, 'Network error sending feedback. Please try again.', 'error');
    } finally {
      if (submitButton) {
        submitButton.disabled = false;
      }
    }
  });
}

if (typeof document !== 'undefined') {
  const boot = () => initFeedbackForm(document.getElementById('feedback-form'));
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }
}
