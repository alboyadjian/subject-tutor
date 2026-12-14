# frozen_string_literal: true

require 'erb'
require 'kramdown'
require 'kramdown-parser-gfm'

# Renders GFM Markdown for study prompts and tutor replies while keeping KaTeX
# `$...$` and `$$...$$` spans intact.
module Markdown
  DISPLAY_MATH_RE = /\$\$(.+?)\$\$/m
  INLINE_MATH_RE = /(?<!\\)\$([^$\n]+?)(?<!\\)\$/
  KRAMDOWN_OPTIONS = {
    auto_ids: false,
    hard_wrap: false,
    html_to_native: false,
    input: 'GFM',
    math_engine: nil
  }.freeze

  class << self
    # Converts `source_text` to sanitized HTML, escaping and restoring `$...$` /
    # `$$...$$` math spans so Kramdown does not alter TeX underscores or braces.
    #
    # Examples:
    #   Markdown.render('Solve $x_1 + x_2$')
    #   # => "<p>Solve $x_1 + x_2$</p>\n"
    #   Markdown.render('')
    #   # => ""
    def render(source_text)
      return '' if source_text.nil? || source_text.to_s.empty?

      protected_text, math_tokens = protect_math_spans(source_text.to_s)
      rendered_html = Kramdown::Document.new(protected_text, **KRAMDOWN_OPTIONS).to_html
      restore_math_spans(sanitize_html(rendered_html), math_tokens)
    end

    private def protect_math_spans(source_text)
      math_tokens = {}
      protected_text = [DISPLAY_MATH_RE, INLINE_MATH_RE].reduce(source_text) do |text, pattern|
        text.gsub(pattern) do |match|
          token = "STMATHTOKEN#{math_tokens.size}ENDTOKEN"
          math_tokens[token] = ERB::Util.html_escape(match)
          token
        end
      end

      [protected_text, math_tokens]
    end

    private def restore_math_spans(html, math_tokens)
      math_tokens.reduce(html) do |output, (token, escaped_math)|
        output.gsub(token, escaped_math)
      end
    end

    private def sanitize_html(html)
      html
        .gsub(%r{<\s*script\b[^>]*>.*?<\s*/\s*script\s*>}im, '')
        .gsub(%r{<\s*iframe\b[^>]*>.*?<\s*/\s*iframe\s*>}im, '')
        .gsub(/\son[a-z]+\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)/i, '')
    end
  end
end
