import assert from 'node:assert/strict';
import test from 'node:test';
import {
  insertMathSnippet,
  naturalMathToLatex,
  renderMathPreview,
} from '../../public/javascripts/math_input.js';

test('naturalMathToLatex converts fractions, mixed numbers, negatives, and operators', () => {
  assert.equal(naturalMathToLatex('3/5'), '\\frac{3}{5}');
  assert.equal(naturalMathToLatex('2 1/3'), '2\\frac{1}{3}');
  assert.equal(naturalMathToLatex('-4/7'), '-\\frac{4}{7}');
  assert.equal(naturalMathToLatex('3/5 x 2/3'), '\\frac{3}{5} \\times \\frac{2}{3}');
  assert.equal(naturalMathToLatex('5/6 / 2/3'), '\\frac{5}{6} \\div \\frac{2}{3}');
});

test('insertMathSnippet inserts at cursor and updates selection', () => {
  const input = {
    selectionEnd: 1,
    selectionStart: 1,
    setSelectionRange(start, end) {
      this.selectionStart = start;
      this.selectionEnd = end;
    },
    value: '2',
  };
  insertMathSnippet(input, 'mixed');
  assert.equal(input.value, '2 1/2');
  assert.equal(input.selectionStart, 5);
});

test('renderMathPreview renders KaTeX HTML when katex is provided', () => {
  const previewEl = { innerHTML: '', textContent: '' };
  const fakeKatex = { renderToString: (tex) => `<span class="katex">${tex}</span>` };
  const tex = renderMathPreview('2 1/3', previewEl, fakeKatex);

  assert.equal(tex, '2\\frac{1}{3}');
  assert.equal(previewEl.innerHTML, 'Preview: <span class="katex">2\\frac{1}{3}</span>');
});
