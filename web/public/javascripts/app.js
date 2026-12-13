/**
 * Renders KaTeX math expressions across the page while keeping MathML
 * annotations intact for Screen context extraction.
 * @private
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
