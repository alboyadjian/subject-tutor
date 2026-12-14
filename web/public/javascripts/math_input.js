const SNIPPETS = {
  divide: ' ÷ ',
  fraction: '/',
  mixed: ' 1/2',
  multiply: ' × ',
};

/**
 * Converts Year 7 keyboard maths shorthand into LaTeX for KaTeX preview.
 *
 * Applies mixed numbers before simple fractions, and simple fractions before
 * spaced `/` division operators, so `3/5 / 2/3` does not become nested fractions.
 *
 * @example
 * naturalMathToLatex('3/5') // => '\\frac{3}{5}'
 * @example
 * naturalMathToLatex('2 1/3') // => '2\\frac{1}{3}'
 * @example
 * naturalMathToLatex('-4/7') // => '-\\frac{4}{7}'
 * @example
 * naturalMathToLatex('5/6 / 2/3') // => '\\frac{5}{6} \\div \\frac{2}{3}'
 * @example
 * naturalMathToLatex('') // => ''
 *
 * @param {string} rawInput Natural-keyboard answer text from the student.
 * @return {string} LaTeX expression, or empty string when blank.
 */
export function naturalMathToLatex(rawInput) {
  const trimmed = String(rawInput || '').trim();
  if (!trimmed) {
    return '';
  }

  let tex = trimmed;
  tex = tex.replace(/(^|[\s(+\-*×·÷/])(-?\d+)\s+(\d+)\/(\d+)/g, '$1$2\\frac{$3}{$4}');
  tex = tex.replace(/(-?\d+)\/(\d+)/g, (_, num, den) => {
    if (num.startsWith('-')) {
      return `-\\frac{${num.slice(1)}}{${den}}`;
    }
    return `\\frac{${num}}{${den}}`;
  });
  tex = tex.replace(/\s+[xX]\s+/g, ' \\times ');
  tex = tex.replace(/[×*·]/g, ' \\times ');
  tex = tex.replace(/÷/g, ' \\div ');
  tex = tex.replace(/\s+\/\s+/g, ' \\div ');
  return tex.replace(/\s+/g, ' ').trim();
}

/**
 * Inserts a maths snippet at the input's selection, mutating `inputEl.value`
 * and moving the caret past the inserted text.
 *
 * No-ops when `inputEl` is missing or `kind` is not one of `'fraction'`,
 * `'mixed'`, `'multiply'`, or `'divide'`.
 *
 * @example
 * // inputEl.value === '2', caret at end:
 * insertMathSnippet(inputEl, 'mixed') // inputEl.value becomes '2 1/2'
 *
 * @param {HTMLInputElement} inputEl Target final-answer input.
 * @param {string} kind Snippet key: `'fraction'`, `'mixed'`, `'multiply'`, or `'divide'`.
 * @return {void}
 */
export function insertMathSnippet(inputEl, kind) {
  const snippet = SNIPPETS[kind];
  if (!inputEl || !snippet) {
    return;
  }

  const value = String(inputEl.value || '');
  const start = typeof inputEl.selectionStart === 'number' ? inputEl.selectionStart : value.length;
  const end = typeof inputEl.selectionEnd === 'number' ? inputEl.selectionEnd : value.length;
  inputEl.value = `${value.slice(0, start)}${snippet}${value.slice(end)}`;
  if (typeof inputEl.setSelectionRange === 'function') {
    const pos = start + snippet.length;
    inputEl.setSelectionRange(pos, pos);
  }
  if (typeof inputEl.focus === 'function') {
    inputEl.focus();
  }
}

/**
 * Updates `previewEl` with the live KaTeX preview for `rawInput`.
 *
 * Falls back to plain-text LaTeX when `katex` is unavailable, and shows a
 * formatting hint when `rawInput` is blank.
 *
 * @param {string} rawInput Current student answer text.
 * @param {?Element} previewEl Pill element to update; no DOM write if null.
 * @param {?object=} katexObj KaTeX instance override; defaults to `window.katex`.
 * @return {string} Generated LaTeX string, or empty string when blank.
 */
export function renderMathPreview(rawInput, previewEl, katexObj = null) {
  const tex = naturalMathToLatex(rawInput);
  if (!previewEl) {
    return tex;
  }

  if (!tex) {
    previewEl.textContent = 'Preview: type a fraction like 3/5 or 2 1/3';
    return '';
  }

  const katexLib = katexObj || (typeof window !== 'undefined' ? window.katex : null);
  if (katexLib && typeof katexLib.renderToString === 'function') {
    const rendered = katexLib.renderToString(tex, { output: 'htmlAndMathml', throwOnError: false });
    previewEl.innerHTML = `Preview: ${rendered}`;
  } else {
    previewEl.textContent = `Preview: ${tex}`;
  }
  return tex;
}

/**
 * Attaches live KaTeX preview and quick-insert handlers to every
 * `[data-math-input-widget]` container. No-ops when `rootDocument` is null.
 *
 * @param {?Document} rootDocument Document to scan; defaults to global `document`.
 * @return {void}
 */
export function initMathInputs(rootDocument = typeof document !== 'undefined' ? document : null) {
  if (!rootDocument || typeof rootDocument.querySelectorAll !== 'function') {
    return;
  }

  const widgets = Array.from(rootDocument.querySelectorAll('[data-math-input-widget]'));
  widgets.forEach((widget) => {
    const inputEl = widget.querySelector('[data-math-input]');
    const previewEl = widget.querySelector('[data-math-preview]');
    if (!inputEl) {
      return;
    }

    const refresh = () => renderMathPreview(inputEl.value, previewEl);
    inputEl.addEventListener('input', refresh);

    const buttons = Array.from(widget.querySelectorAll('[data-math-insert]'));
    buttons.forEach((btn) => {
      btn.addEventListener('click', () => {
        insertMathSnippet(inputEl, btn.dataset.mathInsert);
        refresh();
      });
    });
    refresh();
  });
}

if (typeof document !== 'undefined') {
  const boot = () => initMathInputs(document);
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }
}
