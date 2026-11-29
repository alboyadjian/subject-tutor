# Research: Ingestion of Slide Decks, Visual Sources, and Mathematical Notation

> **Ticket**: [alboyadjian/subject-tutor#10](https://github.com/alboyadjian/subject-tutor/issues/10)  
> **Question**: How should Subject Tutor ingest and represent non-text-friendly class materials—specifically slide decks (`.pptx`) with heavy visual content and mathematics worksheets where plain text extraction corrupts notation—across a provider-agnostic LLM layer?

---

## Executive Summary

1. **Slide Decks (`.pptx`): Gemini accepts `.pptx` natively with slide vision, while OpenAI and Anthropic require conversion or unzipping.**
   - The **Gemini API** (inline payload, Files API, and File Search) natively accepts `.pptx` (`application/vnd.openxmlformats-officedocument.presentationml.presentation`) up to **2,000 slides**, rendering each slide visually alongside its text layer ([Gemini API Document Processing](https://ai.google.dev/gemini-api/docs/document-processing)).
   - **OpenAI (`input_file`)** extracts **text only** from `.pptx` files and drops embedded slide images/charts; OpenAI explicitly recommends converting `.pptx` to PDF first for visual comprehension ([OpenAI File Inputs Guide](https://platform.openai.com/docs/guides/pdf-files)).
   - **Anthropic (`document` blocks)** natively accepts only `application/pdf` and plain-text formats; handling `.pptx` directly requires either pre-conversion to PDF or invoking Anthropic's container-based `pptx` Agent Skill with code execution ([Anthropic PDF & Document Support](https://docs.anthropic.com/en/docs/build-with-claude/pdf-support)).
   - **Implication**: Because a browser-first or lightweight serverless ingestion pipeline should avoid a heavy headless LibreOffice deployment if possible, unpacking the `.pptx` ZIP archive (`ppt/slides/slide*.xml` + `ppt/notesSlides/*.xml` + `ppt/media/*`)—or running a one-time multimodal ingestion pass via Gemini—provides a clean, provider-agnostic extraction path without loss of embedded visual diagrams.

2. **Mathematics Worksheets (Glyph-Corrupted PDFs): One-time multimodal transcription into Markdown + LaTeX (`$...$` / `$$...$$`) dominates raw per-turn PDF/image passing.**
   - When PDFs encode stacked fractions, radicals, and operators as positioned glyphs lacking a valid Unicode reading order, plain-text extractors (`pdf.js`, `pdftotext`, `pypdf`) emit unusable symbol sequences.
   - Gemini's native PDF vision (`application/pdf`) renders every page as an image at **258 tokens/page** on Gemini 2.5 models (or **280 / 560 / 1,120 tokens/page** at `low` / `medium` / `high` `media_resolution` on Gemini 3+ models), while raw rasterized page images (`>384px` on either axis) are tiled into `768x768` pixel crops at **258 tokens/tile** (typically 1,032–1,548 tokens/page at 150–200 DPI) ([Gemini API Document Processing](https://ai.google.dev/gemini-api/docs/document-processing), [Gemini API Image Understanding](https://ai.google.dev/gemini-api/docs/image-understanding)).
   - Passing raw PDF bytes on every turn of an interactive study loop (Diagnostic -> Gap-filling -> Capstone) forces non-Gemini BYOK providers into steep per-turn token charges (~1,500–3,000 tokens/page on Claude and OpenAI) and risks nondeterministic re-reading of dense exponents or subscripts across turns.
   - Running a **one-time multimodal ingestion pass** (using native PDF vision or page renders) to transcribe pages into **normalized Markdown + LaTeX (`$...$` / `$$...$$`)** plus cropped visual assets reduces per-turn context to ~150–400 text tokens per page, locks in a deterministic human-auditable representation of every formula, and works identically across all text and multimodal LLMs.

3. **Provider-Agnostic At-Ingestion Representation ("Normalized Source Document"):**
   - Every uploaded material (`.pdf`, `.pptx`, images, or text) should be compiled **once at ingestion time** into a canonical sequence of **Source Units** (pages or slides), each containing:
     1. `markdown`: Structured Markdown text with inline (`$...$`) and display (`$$...$$`) LaTeX for all mathematical expressions, plus Markdown tables and transcribed labels.
     2. `visual_assets[]`: Extracted embedded media (from `ppt/media/*`) or bounding-box-cropped figures/diagrams (using Gemini's normalized `[y_min, x_min, y_max, x_max]` coordinates on a `0–1000` scale) stored as standard PNG/WebP blobs with rich semantic descriptions (`alt_text`).
     3. `page_render_uri` *(optional fallback)*: A full-page/slide WebP render attached on demand only when a question targets spatial layout or fine visual detail.

---

## 1. Slide Decks (`.pptx`) with Heavy Visual Content

### 1.1 Native `.pptx` Support Across Providers

| Capability | Google Gemini API (`generateContent`, Files API, File Search) | OpenAI API (Responses / Chat Completions) | Anthropic Claude API (`messages`) |
| :--- | :--- | :--- | :--- |
| **Native `.pptx` MIME Acceptance** | **Yes** (`application/vnd.openxmlformats-officedocument.presentationml.presentation`, `.ppt`, `.odp`) | **Partial** (`input_file` accepts `.pptx` in Responses API, but **text-only**) | **No** in standard `document` blocks (requires code-execution `pptx` Agent Skill or conversion) |
| **Visual Inspection of Slide Images & Layout** | **Yes** — renders each slide visually alongside text across up to **2,000 slides** | **No** — embedded images, charts, and slide layout are ignored unless converted to PDF | **No** — requires converting `.pptx` -> `application/pdf` (up to 100–600 pages) or images |
| **RAG / File Search Support** | **Yes** — Gemini File Search natively chunks and indexes `.pptx` (up to 100 MB/file) | Vector Stores index extracted text only from `.pptx` | N/A (client-managed context / Files API) |
| **Page / Slide Token Cost** | **258 tokens/slide** (Gemini 2.5) or **280 / 560 / 1,120 tokens/slide** (`low`/`medium`/`high` `media_resolution` in Gemini 3+) | If converted to PDF: billed for extracted text + page image tiles (`detail: low` or `high`) | If converted to PDF: billed for extracted text + `28x28`px image patches (~1,500–3,000 tokens/slide) |

*Sources: [Gemini API Document Processing](https://ai.google.dev/gemini-api/docs/document-processing), [Gemini API File Search](https://ai.google.dev/gemini-api/docs/file-search), [OpenAI PDF & File Inputs Guide](https://platform.openai.com/docs/guides/pdf-files), [Anthropic PDF Support](https://docs.anthropic.com/en/docs/build-with-claude/pdf-support).*

### 1.2 Architecture Trade-Offs of `.pptx` Ingestion Strategies

When a slide deck carries essential instructional content inside embedded photos, annotated diagrams, or visual layouts rather than bullet text, three ingestion paths are possible:

#### Strategy A: Direct Native `.pptx` Upload to Gemini API
- **How it works**: Pass the raw `.pptx` file via Gemini's Files API (`client.files.upload`) or inline payload (`application/vnd.openxmlformats-officedocument.presentationml.presentation`). Gemini renders slides server-side and inspects both text and embedded visuals ([Gemini API Document Processing](https://ai.google.dev/gemini-api/docs/document-processing)).
- **Pros**: Zero local rendering dependencies; understands slide spatial layout, arrows, and overlapping shapes; supports server-side page/slide slicing.
- **Cons**: **Provider-locked to Gemini.** If a student studies with a parent-supplied OpenAI or Anthropic BYOK key at runtime, neither provider can visually inspect the raw `.pptx` file. Furthermore, Files API URIs expire after 48 hours unless re-uploaded or converted into a permanent representation ([Gemini API Files Guide](https://ai.google.dev/gemini-api/docs/files)).

#### Strategy B: Office-to-PDF Conversion (`.pptx` -> `.pdf`)
- **How it works**: Convert `.pptx` to `application/pdf` before ingestion so that Gemini, OpenAI, and Anthropic can all consume it via their native multimodal PDF pipelines.
- **Pros**: Preserves exact 2D slide layout, vector shapes, and typography across all three major providers.
- **Cons**: Requires a headless Office rendering runtime (e.g., LibreOffice / `soffice --headless --convert-to pdf`) on the backend or a manual export step by the user. In a lightweight serverless or browser-first architecture, bundling a ~500 MB LibreOffice container image introduces cold-start latency and operational overhead.

#### Strategy C: ZIP/XML Unpacking + Multimodal Synthesis at Ingestion Time
- **How it works**: A `.pptx` file is an Open Packaging Conventions (OPC) ZIP archive. Any standard ZIP library (in browser JS or lightweight backend worker) can deterministically extract:
  - `ppt/slides/slide{N}.xml`: Slide titles, text runs (`<a:t>`), and table cells in slide order.
  - `ppt/notesSlides/notesSlide{N}.xml`: Speaker notes (which frequently contain instructional context hidden from the slide face).
  - `ppt/slides/_rels/slide{N}.xml.rels` -> `ppt/media/*`: The exact embedded PNG, JPEG, or SVG image assets placed on each slide.
- **Pros**: Runs completely in memory with zero external binaries; extracts original full-resolution diagram images without re-compression; exposes speaker notes that visual slide rendering misses.
- **Cons**: Vector-drawn SmartArt or native PowerPoint shapes (`<p:sp>`) that are not raster files in `ppt/media/*` exist only as DrawingML XML rather than standalone image files.
- **Hybrid Resolution**: If Gemini is available at ingestion time, pass the `.pptx` to Gemini **once** during ingestion to produce a rich per-slide Markdown + visual description transcript while simultaneously extracting `ppt/media/*` images from the ZIP archive for permanent storage and UI display. If no Gemini key is available at ingestion (pure OpenAI/Anthropic BYOK), unpack the `.pptx` ZIP archive (`slide{N}.xml` + `notesSlide{N}.xml` + `ppt/media/*`) and run a single vision pass over the extracted `ppt/media/*` images to generate structured slide Markdown.

---

## 2. Maths Worksheets with Glyph-Corrupted Text Layers

### 2.1 Why Plain Text Extraction Fails on Maths PDFs
Many typeset math worksheets (generated by LaTeX/TeX engines, equation editors, or desktop publishing software) encode mathematical notation without semantic structure:
- **Stacked fractions** (`\frac{a+b}{c}`) are stored as three separate positioned text boxes at different `(x, y)` coordinates, with the vinculum (fraction bar) drawn as a vector graphic line rather than a character.
- **Exponents, subscripts, radicals, and matrices** rely purely on 2D glyph placement.
- **Custom math fonts** (e.g., Computer Modern `CMSY`, `CMEX`, `CMMI`) often lack complete `/ToUnicode` CMap tables in older or flattened PDFs, causing standard text extractors (`pdf.js`, `pdftotext`, `pypdf`) to emit garbled control characters, dropped minus signs, or flattened strings (`a + b c` instead of $\frac{a+b}{c}$).

Consequently, **visual inspection is mandatory** for reliable mathematical worksheet ingestion.

### 2.2 Comparing Multimodal PDF Ingestion Modes

We evaluate three ways to process glyph-corrupted math PDFs with Gemini (and BYOK providers):

| Dimension | Option 1: Raw PDF Bytes to Native Multimodal PDF API (`application/pdf`) | Option 2: Rasterize Pages to PNG/WebP Images (`image/png`, `image/webp`) | Option 3: One-Time Multimodal Ingestion -> Markdown + LaTeX (`$...$` / `$$...$$`) |
| :--- | :--- | :--- | :--- |
| **Gemini Input Token Cost** | **258 tokens/page** (Gemini 2.5) or **280 / 560 / 1,120 tokens/page** (`low` / `medium` / `high` `media_resolution` in Gemini 3+) | **258 tokens/tile** (`768x768`px tiles when `>384px`). A 150–200 DPI A4/Letter page (`~1240x1754`px) splits into `2x3 = 6` tiles = **1,548 tokens/page** | **One-time ingestion**: 258–1,120 input tokens/page + ~400–800 output tokens/page.<br>**Subsequent study turns**: **~150–400 text tokens/page** |
| **Monetary Cost (10-page worksheet, Gemini Flash tier @ ~\$0.30/1M in, \$2.50/1M out)** | ~\$0.0008 – \$0.0034 per call (re-billed on every uncached turn or across providers) | ~\$0.0046 per call (6x higher token footprint than native PDF in Gemini 2.5) | **~\$0.01–\$0.02 one-time** at ingestion; **~\$0.0001 per turn** during study sessions |
| **OpenAI / Anthropic BYOK Cost per Turn (10-page PDF)** | **15,000–30,000 input tokens/turn** (~\$0.045–\$0.09/turn on sonnet/4o class models) | **10,000–25,000 input tokens/turn** depending on resolution and tiling | **1,500–4,000 text tokens/turn** (85–90% token reduction on every study turn) |
| **Math Notation Accuracy (Fractions, Exponents, Subscripts)** | **High** at `medium`/`high` resolution; however, if the PDF contains a corrupted text layer alongside the visual render, conflicting text tokens can occasionally bias attention | **Very High** — strips the corrupted PDF `/ToUnicode` text layer completely, forcing pure vision decoding at controllable DPI | **Highest & Deterministic** — once transcribed to LaTeX at high resolution (and optionally verified), every subsequent diagnostic/tutor turn operates on unambiguous symbolic LaTeX |
| **Per-Turn Study Latency** | Higher time-to-first-token (TTFT) if re-encoding or sending multi-MB PDFs across providers | Higher payload bandwidth and vision encoder latency per turn | **Lowest TTFT** — lightweight UTF-8 Markdown + LaTeX text payload |

*Sources: [Gemini API Document Processing](https://ai.google.dev/gemini-api/docs/document-processing), [Gemini API Image Understanding](https://ai.google.dev/gemini-api/docs/image-understanding), [Gemini API Pricing](https://ai.google.dev/gemini-api/docs/pricing), [OpenAI Vision & PDF Guide](https://platform.openai.com/docs/guides/images-vision), [Anthropic Vision & PDF Support](https://docs.anthropic.com/en/docs/build-with-claude/vision).*

### 2.3 Key Findings on Maths Extraction Fidelity
1. **Corrupted Text Layer Contamination vs. Pure Vision**: Both Gemini (`application/pdf`), OpenAI (`input_file`), and Anthropic (`document`) extract embedded digital text *in addition to* rendering the page image ([Gemini API Document Processing](https://ai.google.dev/gemini-api/docs/document-processing), [OpenAI PDF Guide](https://platform.openai.com/docs/guides/pdf-files), [Anthropic PDF Support](https://docs.anthropic.com/en/docs/build-with-claude/pdf-support)). On PDFs where the embedded text layer is actively corrupted (e.g., minus signs mapped to spaces, or numerator/denominator merged into a single integer), instructing the ingestion prompt to **"trust the visual page render over any corrupted embedded text stream and transcribe all mathematical notation into standard LaTeX"**—or passing a clean 150–200 DPI page image when `media_resolution="high"` is needed for tiny exponents—eliminates text-layer interference.
2. **Media Resolution Control**: In Gemini's document processor, standard prose saturates in quality at `media_resolution="medium"` (~560 tokens/page), whereas dense mathematical worksheets with small fractional exponents, matrices, or geometric figure labels benefit from `media_resolution="high"` (~1,120 tokens/page) during the one-time ingestion transcription pass ([Gemini API Document Processing](https://ai.google.dev/gemini-api/docs/document-processing)).
3. **Geometric Figures and Number Lines**: Mathematics worksheets frequently pair symbolic algebra with visual diagrams (graphs of functions, geometric shapes, number lines, Venn diagrams) that cannot be represented purely in LaTeX. During the ingestion transcription pass, the model can return **normalized 2D bounding boxes (`[y_min, x_min, y_max, x_max]` on a `0–1000` scale)** for non-text diagrams so the ingestion pipeline can crop and store those figures as standalone image assets alongside the LaTeX markdown ([Gemini API Image Understanding — Object Detection](https://ai.google.dev/gemini-api/docs/image-understanding)).

---

## 3. Provider-Agnostic Boundary for BYOK Study Loops

### 3.1 The Architectural Problem
Subject Tutor's core loop (**Diagnostic -> Gap-filling -> Capstone**) requires multi-turn conversational reasoning grounded in the assigned class materials. While Gemini Flash is the default engine, parents or self-hosters may configure a **BYOK API key** for OpenAI, Anthropic, or Gemini.

If Subject Tutor stored only raw `.pptx` and `.pdf` blobs and sent them directly to the active provider during study sessions:
- **OpenAI and Anthropic would fail on visual `.pptx` files** (OpenAI strips images from `.pptx`; Anthropic rejects `.pptx` in standard `document` blocks).
- **Multi-turn study sessions would pay repeated vision token penalties** (1,500–3,000 tokens per page on every turn in OpenAI/Anthropic) unless complex provider-specific file caching (`file_id`, prompt caching, or Gemini context caching) was maintained separately per provider.
- **UI rendering and citations would lack a canonical format** for displaying extracted questions, formulas, or slide excerpts to the student.

### 3.2 Recommended Canonical Representation: The Normalized Source Bundle

To decouple **material ingestion** from **multi-turn study execution**, Subject Tutor should normalize all uploaded materials **once at ingestion time** into a provider-agnostic **Normalized Source Bundle**:

```json
{
  "source_id": "src_01J...",
  "original_mime_type": "application/pdf",
  "title": "Unit 3 Worksheet",
  "units": [
    {
      "unit_index": 1,
      "unit_type": "page",
      "markdown": "### Problem 1\nSolve for $x$ in the equation:\n$$\\frac{2x + 5}{x - 3} = 4$$\n\nRefer to Figure 1 for the domain restriction on the coordinate axes.",
      "speaker_notes": null,
      "visual_assets": [
        {
          "asset_id": "fig_p1_1",
          "mime_type": "image/webp",
          "storage_uri": "assets/src_01J/page_1_fig_1.webp",
          "bbox_1000": [420, 150, 780, 850],
          "alt_text": "Coordinate plane showing a rational function with a vertical asymptote at x = 3 and a horizontal asymptote at y = 2."
        }
      ],
      "page_render_uri": "assets/src_01J/page_1_full.webp"
    }
  ]
}
```

### 3.3 Two-Stage Ingestion & Study Pipeline

```mermaid
flowchart LR
    subgraph Ingestion ["1. One-Time Ingestion Pipeline"]
        A["Raw Upload (.pdf, .pptx, image)"] --> B{"Format Router"}
        B -->|".pptx"| C["Unzip XML + ppt/media/* & Multimodal Slide Pass"]
        B -->|".pdf / image"| D["Multimodal Vision Pass (High-Res PDF / Page Renders)"]
        C --> E["Normalized Source Bundle (Markdown + LaTeX + Cropped WebP Assets)"]
        D --> E
    end

    subgraph Runtime ["2. Provider-Agnostic Study Loop (Diagnostic -> Gap-Filling -> Capstone)"]
        E --> F["Prompt Assembler (Markdown + LaTeX + Relevant Asset Images)"]
        F --> G["Gemini Flash (Default)"]
        F --> H["OpenAI BYOK (Chat / Responses)"]
        F --> I["Anthropic BYOK (Messages)"]
    end
```

1. **Ingestion Stage (Runs Once per Uploaded Material)**:
   - **For `.pptx`**: Unpack the `.pptx` ZIP archive to extract slide text (`ppt/slides/slide*.xml`), speaker notes (`ppt/notesSlides/*.xml`), and native embedded media (`ppt/media/*`). Run a single multimodal pass (using Gemini native `.pptx` vision when a Gemini key is present, or passing the unpacked slide text + `ppt/media/*` images to the active BYOK vision model) to synthesize clean per-slide Markdown, LaTeX, and detailed `alt_text` descriptions for every embedded diagram.
   - **For `.pdf` (including glyph-corrupted math worksheets)**: Render pages to WebP (`~150–200 DPI`) for fallback storage and cropping, and run a single multimodal extraction pass (using Gemini native PDF vision at `media_resolution="high"` or passing page renders to the configured BYOK vision model) with structured JSON output that transcribes all text and math into **Markdown + LaTeX (`$...$` / `$$...$$`)** and emits `[y_min, x_min, y_max, x_max]` bounding boxes (`0–1000` scale) for non-textual diagrams. Crop those bounding boxes from the page render into standalone WebP `visual_assets`.
2. **Runtime Study Loop (Runs on Every Turn Across Any Provider)**:
   - **Default Text + LaTeX Fast Path**: During Diagnostic, Gap-filling, and Capstone turns, feed the normalized `markdown` (containing LaTeX formulas and rich `alt_text` descriptions of figures) into the prompt. Every provider (Gemini, OpenAI, Anthropic, or open-weights models) natively reads and writes Markdown + LaTeX at minimal text-token cost (~150–400 tokens/page) and low latency.
   - **On-Demand Visual Attachment**: When a unit contains `visual_assets` critical to answering a visual problem (or when a student asks about a specific diagram), attach only the relevant cropped `image/webp` asset (or `page_render_uri`) as a standard multimodal image block—a format universally supported by Gemini, OpenAI, and Anthropic without any PDF or Office parsing incompatibility.

---

## 4. Summary of Recommendations for Subject Tutor MVP

1. **Never rely on plain-text PDF extraction for STEM materials**: Treat all PDFs as potentially visual/glyph-positioned documents and route them through a multimodal vision transcription step at ingestion time.
2. **Standardize on Markdown + KaTeX/LaTeX (`$...$` and `$$...$$`) + WebP Visual Assets as the internal source schema**: This schema renders natively in the browser UI (via KaTeX) and works across every LLM provider without proprietary file-upload lock-in.
3. **Avoid server-side LibreOffice dependencies for `.pptx`**: Combine lightweight ZIP unpacking (`ppt/slides/*.xml`, `ppt/notesSlides/*.xml`, `ppt/media/*`) with Gemini's native `.pptx` multimodal support (or vision over `ppt/media/*` for non-Gemini BYOK users) to capture both speaker notes and embedded visuals cleanly.
