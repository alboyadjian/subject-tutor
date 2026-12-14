/**
 * Renders KaTeX math across the document body on page load.
 *
 * Uses `htmlAndMathml` output because `replaceKatexAnnotations` in `feedback.js`
 * reads the hidden TeX `<annotation>` node instead of rendered HTML text.
 *
 * @return {void}
 */
function renderPageMath() {
  if (typeof window.renderMathInElement !== 'function') {
    return;
  }

  window.renderMathInElement(document.body, {
    delimiters: [
      { display: true, left: '$$', right: '$$' },
      { display: false, left: '$', right: '$' },
      { display: true, left: '\\[', right: '\\]' },
      { display: false, left: '\\(', right: '\\)' },
    ],
    output: 'htmlAndMathml',
    throwOnError: false,
  });
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', renderPageMath);
} else {
  renderPageMath();
}
