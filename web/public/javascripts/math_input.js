const SNIPPETS = {
  divide: ' ÷ ',
  fraction: '/',
  mixed: ' 1/2',
  multiply: ' × ',
};

/**
 * Converts Year 7 natural-keyboard maths notation into LaTeX for KaTeX preview.
 * @param {string} rawInput Raw student input string.
 * @return {string} LaTeX string or empty string when blank.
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
 * Inserts a maths snippet at the input's current cursor position.
 * @param {HTMLInputElement} inputEl Target answer input element.
 * @param {string} kind Snippet key (fraction, mixed, multiply, divide).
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
 * Renders the live KaTeX preview pill for a maths input value.
 * @param {string} rawInput Current student input.
 * @param {?Element} previewEl Preview container element.
 * @param {?object=} katexObj Optional KaTeX instance (defaults to window.katex).
 * @return {string} Generated LaTeX string.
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
 * Wires live KaTeX preview and quick-insert buttons on all maths input widgets.
 * @param {?Document} rootDocument Document to scan.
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
