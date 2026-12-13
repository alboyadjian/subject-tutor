# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Markdown do
  describe '.render' do
    it 'renders GFM tables, lists, and bold emphasis' do
      source = <<~MD
        | Fraction | Decimal |
        |---|---|
        | 1/2 | 0.5 |

        - **Core** idea
      MD

      html = described_class.render(source)

      expect(html).to include('<table>', '<td>1/2</td>', '<strong>Core</strong>')
    end

    it 'preserves inline and display LaTeX delimiters verbatim for KaTeX' do
      source = <<~MD
        Solve $3/5 + 1/5$ and show:

        $$\\frac{2}{3} + \\frac{1}{4} = \\frac{11}{12}$$
      MD

      html = described_class.render(source)

      expect(html).to include('$3/5 + 1/5$', '$$\frac{2}{3} + \frac{1}{4} = \frac{11}{12}$$')
    end

    it 'omits MathJax script tags when rendering math' do
      source = 'Inline $x + 1$ math'

      html = described_class.render(source)

      expect(html).not_to include('math/tex')
    end

    it 'strips script tags and inline event handlers' do
      source = '<script>alert(1)</script><p onclick="evil()">Safe</p>'

      html = described_class.render(source)

      expect([html.include?('<script'), html.include?('onclick=')]).to eq([false, false])
    end
  end
end
