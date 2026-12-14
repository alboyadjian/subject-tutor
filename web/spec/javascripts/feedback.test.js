import assert from 'node:assert/strict';
import test from 'node:test';
import {
  buildFeedbackPayload,
  buildScreenContext,
  collectScreenItems,
  CONSENT_STORAGE_KEY,
  HIGHLIGHT_CLASS,
  initFeedbackForm,
  readConsentPreference,
  truncateScreenContext,
  writeConsentPreference,
} from '../../public/javascripts/feedback.js';
import { createMemoryStorage, FakeDocument } from './dom_helper.js';

test('collectScreenItems serializes single element as string and multiple as ordered array', () => {
  const doc = new FakeDocument();
  const prompt = doc.createElement('p', { class: 'feedback-item-prompt' });
  prompt.append('Explain osmosis.');

  const step1 = doc.createElement('li', { class: 'feedback-item-step' });
  step1.append('First step');
  const step2 = doc.createElement('li', { class: 'feedback-item-step' });
  step2.append('Second step');

  doc.body.append(prompt, step1, step2);

  assert.deepEqual(collectScreenItems(doc), {
    prompt: 'Explain osmosis.',
    step: ['First step', 'Second step'],
  });
});

test('collectScreenItems extracts live form control values directly and inside containers', () => {
  const doc = new FakeDocument();

  const directInput = doc.createElement('input', {
    class: 'feedback-item-answer',
    type: 'text',
    value: 'initial',
  });
  directInput.value = '3/4';

  const container = doc.createElement('div', { class: 'feedback-item-work' });
  const nestedArea = doc.createElement('textarea');
  nestedArea.value = 'Edited draft';
  const nestedCheck = doc.createElement('input', { type: 'checkbox', value: 'metric' });
  nestedCheck.checked = true;
  const nestedSelect = doc.createElement('select');
  const opt = doc.createElement('option', { value: 'hard' });
  opt.append('Hard');
  nestedSelect.selectedOptions = [opt];

  container.append('Draft:', nestedArea, nestedCheck, nestedSelect);
  doc.body.append(directInput, container);

  assert.deepEqual(collectScreenItems(doc), {
    answer: '3/4',
    work: 'Draft: Edited draft checked: metric Hard',
  });
});

test('collectScreenItems hard-excludes password inputs and data-feedback-redact subtrees', () => {
  const doc = new FakeDocument();

  const secretInput = doc.createElement('input', {
    class: 'feedback-item-secret',
    type: 'password',
    value: 'sk-1234',
  });
  secretInput.value = 'sk-live-secret';

  const redactedContainer = doc.createElement('div', {
    'class': 'feedback-item-byok',
    'data-feedback-redact': '',
  });
  redactedContainer.append('sk-redacted');

  const safeWrapper = doc.createElement('div', { class: 'feedback-item-settings' });
  const safeLabel = doc.createElement('span');
  safeLabel.append('Provider: OpenAI');
  const hiddenSecret = doc.createElement('span', { 'data-feedback-redact': '' });
  hiddenSecret.append('do-not-capture');
  const nestedPw = doc.createElement('input', { type: 'password' });
  nestedPw.value = 'pw-value';

  safeWrapper.append(safeLabel, hiddenSecret, nestedPw);
  doc.body.append(secretInput, redactedContainer, safeWrapper);

  assert.deepEqual(collectScreenItems(doc), {
    settings: 'Provider: OpenAI',
  });
});

test('collectScreenItems replaces .katex nodes with TeX annotation source', () => {
  const doc = new FakeDocument();
  const card = doc.createElement('div', { class: 'feedback-item-question' });
  const katex = doc.createElement('span', { class: 'katex' });
  const mathml = doc.createElement('span', { class: 'katex-mathml' });
  const annotation = doc.createElement('annotation', { encoding: 'application/x-tex' });
  annotation.append('\\frac{3}{4}');
  mathml.append(annotation);
  const katexHtml = doc.createElement('span', { class: 'katex-html' });
  katexHtml.append('3 4');
  katex.append(mathml, katexHtml);

  card.append('Simplify ', katex, ' please.');
  doc.body.append(card);

  assert.deepEqual(collectScreenItems(doc), {
    question: 'Simplify \\frac{3}{4} please.',
  });
});

test('truncateScreenContext caps serialized JSON at 32 KB with [truncated] suffix', () => {
  const largeText = 'a'.repeat(40000);
  const truncated = truncateScreenContext({
    appVersion: 'v1',
    items: { passage: largeText },
    path: '/modules/1',
    viewport: { height: 800, width: 1200 },
  });

  const bytes = new TextEncoder().encode(JSON.stringify(truncated)).length;
  assert.ok(bytes <= 32 * 1024);
  assert.ok(truncated.items.passage.endsWith('[truncated]'));
});

test('consent preference defaults to true, persists toggles, and omits metadata', () => {
  const storage = createMemoryStorage();
  assert.equal(readConsentPreference(storage), true);

  writeConsentPreference(storage, false);
  assert.equal(storage.getItem(CONSENT_STORAGE_KEY), 'false');
  assert.equal(readConsentPreference(storage), false);

  let providerCalled = false;
  const payload = buildFeedbackPayload({
    csrfToken: 'tok',
    includeContext: false,
    message: 'Something broke',
    screenContextProvider: () => {
      providerCalled = true;
      return buildScreenContext();
    },
  });

  assert.equal(providerCalled, false);
  assert.equal('screenContext' in payload, false);
  assert.deepEqual(Object.keys(payload).sort(), ['_csrf', 'message', 'website']);
});

test('initFeedbackForm submits async, keeps checkbox, and clears textarea', async () => {
  const doc = new FakeDocument();
  const storage = createMemoryStorage();
  const form = doc.createElement('form', { 'action': '/feedback', 'data-app-version': 'test@1' });
  const csrf = doc.createElement('input', { name: '_csrf', type: 'hidden', value: 'csrf123' });
  const website = doc.createElement('input', { name: 'website', type: 'text', value: '' });
  const message = doc.createElement('textarea', { id: 'feedback-message' });
  const checkbox = doc.createElement('input', { id: 'feedback-include-context', type: 'checkbox' });
  const submit = doc.createElement('button', { type: 'submit' });
  const status = doc.createElement('p', { id: 'feedback-status' });
  form.append(csrf, website, message, checkbox, submit, status);

  const studyPrompt = doc.createElement('p', { class: 'feedback-item-prompt' });
  studyPrompt.append('Fraction practice');
  doc.body.append(studyPrompt, form);

  const calls = [];
  initFeedbackForm(form, {
    fetchFn: async (url, init) => {
      calls.push({ body: JSON.parse(init.body), url });
      return { json: async () => ({ ok: true }), ok: true };
    },
    locationObj: { pathname: '/study' },
    rootDocument: doc,
    storage,
    windowObj: { innerHeight: 768, innerWidth: 1024 },
  });

  assert.equal(checkbox.checked, true);
  message.value = 'Confusing question';
  await form.dispatchEvent({ preventDefault() {}, type: 'submit' });

  assert.equal(calls.length, 1);
  assert.equal(calls[0].body.screenContext.path, '/study');
  assert.equal(calls[0].body.screenContext.items.prompt, 'Fraction practice');
  assert.equal(message.value, '');
  assert.equal(checkbox.checked, true);
  assert.match(status.textContent, /Thanks/);
});

test('initFeedbackForm preserves textarea and shows inline error on failed response', async () => {
  const doc = new FakeDocument();
  const form = doc.createElement('form', { action: '/feedback' });
  const csrf = doc.createElement('input', { name: '_csrf', type: 'hidden', value: 'csrf123' });
  const message = doc.createElement('textarea', { id: 'feedback-message' });
  const checkbox = doc.createElement('input', { id: 'feedback-include-context', type: 'checkbox' });
  const status = doc.createElement('p', { id: 'feedback-status' });
  form.append(csrf, message, checkbox, status);
  doc.body.append(form);

  initFeedbackForm(form, {
    fetchFn: async () => ({
      json: async () => ({ error: 'Too many feedback reports right now.' }),
      ok: false,
    }),
    rootDocument: doc,
    storage: createMemoryStorage(),
  });

  message.value = 'Keep my draft';
  await form.dispatchEvent({ preventDefault() {}, type: 'submit' });

  assert.equal(message.value, 'Keep my draft');
  assert.equal(status.textContent, 'Too many feedback reports right now.');
});

test('initFeedbackForm hides consent and explainer when zero capturable items exist', async () => {
  const doc = new FakeDocument();
  const storage = createMemoryStorage();
  const form = doc.createElement('form', { 'action': '/feedback', 'data-app-version': 'test@1' });
  const csrf = doc.createElement('input', { name: '_csrf', type: 'hidden', value: 'csrf123' });
  const message = doc.createElement('textarea', { id: 'feedback-message' });
  const consentGroup = doc.createElement('div', { id: 'feedback-consent-group', hidden: '' });
  const consentLabel = doc.createElement('label', { class: 'feedback-consent' });
  const checkbox = doc.createElement('input', { id: 'feedback-include-context', type: 'checkbox' });
  const submit = doc.createElement('button', { type: 'submit' });
  const explainer = doc.createElement('div', { id: 'feedback-context-explainer', hidden: '' });
  const status = doc.createElement('p', { id: 'feedback-status' });
  consentLabel.append(checkbox);
  consentGroup.append(consentLabel);
  form.append(csrf, message, consentGroup, submit, explainer, status);

  const redactedOnly = doc.createElement('div', {
    'class': 'feedback-item-secret',
    'data-feedback-redact': '',
  });
  redactedOnly.append('Hidden');
  doc.body.append(redactedOnly, form);

  const calls = [];
  initFeedbackForm(form, {
    fetchFn: async (url, init) => {
      calls.push(JSON.parse(init.body));
      return { json: async () => ({ ok: true }), ok: true };
    },
    locationObj: { pathname: '/privacy' },
    rootDocument: doc,
    storage,
    windowObj: { innerHeight: 768, innerWidth: 1024 },
  });

  assert.equal(consentGroup.hidden, true);
  assert.equal(explainer.hidden, true);
  assert.equal(storage.getItem(CONSENT_STORAGE_KEY), null);

  await message.dispatchEvent({ type: 'focus' });
  await consentLabel.dispatchEvent({ type: 'mouseenter' });
  assert.equal(explainer.hidden, true);
  assert.equal(redactedOnly.classList.contains(HIGHLIGHT_CLASS), false);

  message.value = 'Typo on privacy page';
  await form.dispatchEvent({ preventDefault() {}, type: 'submit' });

  assert.equal(calls.length, 1);
  assert.equal('screenContext' in calls[0], false);
  assert.deepEqual(Object.keys(calls[0]).sort(), ['_csrf', 'message', 'website']);
});

function createContextTestDom(doc) {
  const form = doc.createElement('form', { action: '/feedback' });
  const csrf = doc.createElement('input', { name: '_csrf', type: 'hidden', value: 'csrf123' });
  const message = doc.createElement('textarea', { id: 'feedback-message' });
  const consentGroup = doc.createElement('div', { id: 'feedback-consent-group', hidden: '' });
  const consentLabel = doc.createElement('label', { class: 'feedback-consent' });
  const checkbox = doc.createElement('input', { id: 'feedback-include-context', type: 'checkbox' });
  const submit = doc.createElement('button', { type: 'submit' });
  const explainer = doc.createElement('div', { id: 'feedback-context-explainer', hidden: '' });
  const status = doc.createElement('p', { id: 'feedback-status' });
  consentLabel.append(checkbox);
  consentGroup.append(consentLabel);
  form.append(csrf, message, consentGroup, submit, explainer, status);

  const capturable = doc.createElement('p', { class: 'feedback-item-prompt' });
  capturable.append('Explain osmosis.');
  const redacted = doc.createElement('div', {
    'class': 'feedback-item-secret',
    'data-feedback-redact': '',
  });
  redacted.append('Secret');
  doc.body.append(capturable, redacted, form);

  return { capturable, checkbox, consentGroup, consentLabel, explainer, form, message, redacted };
}

test('initFeedbackForm shows explainer when checked and highlights on textarea focus', async () => {
  const doc = new FakeDocument();
  const storage = createMemoryStorage();
  const {
    capturable,
    consentGroup,
    consentLabel,
    explainer,
    form,
    message,
    redacted,
  } = createContextTestDom(doc);

  initFeedbackForm(form, {
    fetchFn: async () => ({ json: async () => ({ ok: true }), ok: true }),
    rootDocument: doc,
    storage,
  });

  assert.equal(consentGroup.hidden, false);
  assert.equal(explainer.hidden, false);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), false);

  await message.dispatchEvent({ type: 'focus' });
  assert.equal(explainer.hidden, false);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), true);
  assert.equal(redacted.classList.contains(HIGHLIGHT_CLASS), false);

  await message.dispatchEvent({ type: 'blur' });
  assert.equal(explainer.hidden, false);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), false);

  await consentLabel.dispatchEvent({ type: 'mouseenter' });
  assert.equal(explainer.hidden, false);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), false);

  message.value = 'Looks good';
  await form.dispatchEvent({ preventDefault() {}, type: 'submit' });
  assert.equal(explainer.hidden, false);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), false);
});

test('initFeedbackForm hides explainer when unchecked and previews on hover', async () => {
  const doc = new FakeDocument();
  const storage = createMemoryStorage();
  const {
    capturable,
    checkbox,
    consentLabel,
    explainer,
    form,
    message,
    redacted,
  } = createContextTestDom(doc);

  initFeedbackForm(form, {
    fetchFn: async () => ({ json: async () => ({ ok: true }), ok: true }),
    rootDocument: doc,
    storage,
  });

  await consentLabel.dispatchEvent({ type: 'mouseenter' });
  checkbox.checked = false;
  await checkbox.dispatchEvent({ type: 'change' });
  assert.equal(storage.getItem(CONSENT_STORAGE_KEY), 'false');
  assert.equal(explainer.hidden, true);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), false);

  await message.dispatchEvent({ type: 'focus' });
  assert.equal(explainer.hidden, true);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), false);
  await message.dispatchEvent({ type: 'blur' });

  await consentLabel.dispatchEvent({ type: 'mouseenter' });
  assert.equal(explainer.hidden, false);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), true);
  assert.equal(redacted.classList.contains(HIGHLIGHT_CLASS), false);

  await consentLabel.dispatchEvent({ type: 'mouseleave' });
  assert.equal(explainer.hidden, true);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), false);

  await consentLabel.dispatchEvent({ type: 'mouseenter' });
  checkbox.checked = true;
  await checkbox.dispatchEvent({ type: 'change' });
  assert.equal(explainer.hidden, false);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), false);
});

test('initFeedbackForm respects persisted unchecked preference on load', () => {
  const doc = new FakeDocument();
  const storage = createMemoryStorage();
  storage.setItem(CONSENT_STORAGE_KEY, 'false');
  const { capturable, checkbox, consentGroup, explainer, form } = createContextTestDom(doc);

  initFeedbackForm(form, { rootDocument: doc, storage });

  assert.equal(consentGroup.hidden, false);
  assert.equal(checkbox.checked, false);
  assert.equal(explainer.hidden, true);
  assert.equal(capturable.classList.contains(HIGHLIGHT_CLASS), false);
});
