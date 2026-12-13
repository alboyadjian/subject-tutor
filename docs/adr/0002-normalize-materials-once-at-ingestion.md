# ADR 2: Compile uploaded Materials once at ingestion into a Normalized Source Bundle

- **Author**: Contributors
- **Status**: Accepted
- **Type**: Architectural Decision

## Context

Students upload varied class **Materials** across humanities and maths: markdown study guides, image-heavy `.pptx` slide decks (up to **~19 MB** with dozens of embedded maps and photographs), and maths worksheet PDFs whose stacked fractions are drawn as positioned glyphs without a readable Unicode text layer. Plain text extraction corrupts those fraction glyphs into unreadable punctuation.

At the same time, native file support differs across the providers behind `SubjectTutor::LLM::Provider`:
- Gemini accepts `.pptx` and `application/pdf` natively at **258–1,120 tokens/page**.
- OpenAI extracts text only from `.pptx` uploads, dropping embedded slide images and diagrams unless converted to PDF.
- Anthropic accepts `application/pdf` and plain text, rejecting `.pptx` files directly.

Re-sending raw PDFs or rasterized page images on every study turn costs **1,500–3,000 input tokens/page** on OpenAI and Anthropic **BYOK** keys. Across a 20-turn study session on a 10-page module, raw visual attachments would consume **300,000–600,000 input tokens** and repeatedly expose visual decoding to corrupted embedded PDF text streams.

## Decision

We will compile every uploaded **Material** once during asynchronous ingestion into a provider-agnostic **Normalized Source Bundle** in S3 (`bundle.json` + extracted `.webp` images), paired with a frozen **Concept map** and Ruby-verified maths answer keys in DynamoDB. Live study turns will read normalized Markdown + LaTeX text and attach individual `.webp` assets only when a prompt references a specific figure.

Prerequisites:
- a private S3 bucket (`<project>-<env>-materials`) storing raw uploads and normalized bundle outputs, provisioned by Terraform
- pure-Ruby `rubyzip` and `pdf-reader` gems in the application `Gemfile`

1. Ingestion runs a local pre-filter before calling an LLM so clean text costs **0 vision tokens**. Markdown and plain-text files pass straight through, `pdf-reader` extracts PDF pages whose text layer is intact and free of positioned math glyphs or figures, and `rubyzip` unpacks `.pptx` archives in memory (`ppt/slides/slide*.xml`, `ppt/notesSlides/*.xml`, and `ppt/media/*`) so text-only slides skip multimodal vision completely.
2. Visual `.pptx` slides and PDF pages containing maths notation, garbled glyph streams, or diagrams run through a one-time multimodal transcription pass on the student's active LLM provider. The ingestion prompt instructs the model to trust visual rendering over embedded PDF text streams and emits structured Markdown, inline and display LaTeX (`$...$` / `$$...$$`), and semantic descriptions for visual assets.
3. At the end of ingestion, the pipeline synthesizes the module's canonical **Concept map** (`CONCEPT_MAP#v1` in DynamoDB), separating non-leaking `reference_answer` rubrics from student-facing prompts and recording `source_notes` where uploaded handouts contain factual typos or contradictions.
4. For maths worksheets, ingestion parses extracted numerical and fraction expressions and computes exact canonical answers and lowest-terms reductions using Ruby's standard-library `Rational` class. Live maths turns run the same deterministic Ruby check before asking the LLM to generate coaching feedback.
5. During **Diagnostic**, **Gap-filling**, and **Capstone** turns, prompts consume the normalized Markdown + LaTeX units (**~150–400 text tokens/page**) and attach an extracted `.webp` image only when the active question inspects that visual source.

## Consequences

Compiling **Materials** once at ingestion cuts per-turn study context from **1,500–3,000 tokens/page** to **~150–400 tokens/page** (**85–90% savings**) and removes all runtime PDF and Office parsing from study turns.

### Positive
- Every supported LLM provider (Gemini Flash default, OpenAI **BYOK**, and Anthropic **BYOK**) runs the full study loop over uniform Markdown + LaTeX + `image/webp` inputs.
- Pure-Ruby `rubyzip` and `pdf-reader` keep the deployment artifact small (~5 MB `.zip`) without bundling a ~500 MB headless LibreOffice or C rasterizer stack.
- Deterministic Ruby `Rational` verification prevents LLM arithmetic and fraction-simplification hallucinations on worksheets that ship without answer keys.

### Negative
- Multi-file ingestion can take **30–90 seconds**, exceeding API Gateway HTTP API's 30-second timeout, so uploads must trigger asynchronous background execution with UI status polling (see [ADR 3](0003-ruby-sinatra-on-lambda-with-single-table-dynamodb-and-s3.md)).
- Because the pure-Ruby `.zip` package omits `poppler` and `libvips`, diagrams embedded inside PDF pages are described in Markdown/alt-text rather than cropped into standalone `.webp` files in MVP; embedded `.pptx` media files in `ppt/media/*` are extracted at full resolution.

## Alternatives Considered

**Pass raw PDFs or `.pptx` files to the LLM on every study turn.** Rejected. Re-reading raw documents multiplies per-turn token usage by **5–10x**, drops embedded `.pptx` images on OpenAI **BYOK** keys, fails outright on `.pptx` uploads for Anthropic **BYOK** keys, and re-exposes every turn to corrupted PDF text streams.

**Deploy a container image bundling headless LibreOffice, `pdftoppm`, and `libvips` from day one.** Rejected for MVP. Bundling LibreOffice and native rasterizers enlarges the build and cold-start footprint before the core study loop is proven. Isolating ingestion behind a clean internal interface lets us add container-based PDF diagram cropping later if PDF visual figures require it.

## Resources

- [Issue #9: Gather sample learning-module materials](https://github.com/alboyadjian/subject-tutor/issues/9)
- [Issue #10: Research ingestion of slide decks, visual sources, and maths notation](https://github.com/alboyadjian/subject-tutor/issues/10)
- [Issue #11: Decide how a learning module establishes canonical concepts and handles source errors](https://github.com/alboyadjian/subject-tutor/issues/11)
- [Issue #12: Design subject-aware study loops for maths problem sets and humanities skills](https://github.com/alboyadjian/subject-tutor/issues/12)
- [ADR 3: Run Ruby Sinatra on AWS Lambda with single-table DynamoDB and private S3](0003-ruby-sinatra-on-lambda-with-single-table-dynamodb-and-s3.md)

## Revision History

- 2026-12-13: Initial accepted decision.
