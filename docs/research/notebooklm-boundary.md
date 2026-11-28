# Research: NotebookLM APIs, Boundaries, and Native Features

> **Ticket**: [alboyadjian/subject-tutor#3](https://github.com/alboyadjian/subject-tutor/issues/3)  
> **Question**: What are the technical capabilities, integration boundaries, auth requirements, and native study features of both consumer NotebookLM and Google Workspace / NotebookLM Enterprise APIs—and what constraints govern integrating them into a lightweight open-source web app?

---

## Executive Summary

1. **Neither API exposes NotebookLM as a headless Q&A or Studio study engine.** Both the consumer **Gemini Notebook API** (`notebook.googleapis.com/v1`, Public Preview) and the **NotebookLM Enterprise / Discovery Engine API** (`discoveryengine.googleapis.com/v1alpha`) lack a public programmatic endpoint to submit chat prompts, run RAG queries against a notebook's index, or trigger/export Study Guides, Mind Maps, Flashcards, or Quizzes.
2. **Enterprise APIs are cost- and governance-gated.** NotebookLM Enterprise (under Gemini Enterprise / Gemini Notebook for business) requires a GCP billing account and a minimum **15-license commitment at \$9/license/month** (~\$135/month minimum), plus Cloud Identity or Workforce Identity Federation. It adds programmatic `AudioOverviewService` (`CreateAudioOverview` / `DeleteAudioOverview`) and `DiscoverSourcesService`, but remains unsuitable as a shared backend for a lightweight open-source student app.
3. **Consumer API (Public Preview) enables ToS-compliant notebook & source provisioning—for personal accounts only.** `notebook.googleapis.com/v1` is free during Public Preview and allows OAuth 2.0-authenticated notebook creation and source ingestion (PDFs, web URLs, YouTube videos, Markdown/text), plus an official MCP endpoint (`https://notebook.googleapis.com/mcp`). However, it **rejects Google Workspace / Education accounts (`403 PERMISSION_DENIED`)** and requires the user to have signed into the NotebookLM web UI at least once (`404 NOT_FOUND` otherwise).
4. **Unofficial APIs / browser automation violate Google ToS.** Community MCP servers and Chrome extensions that harvest session cookies or drive headless browsers risk account suspension and break on UI changes; they are unsuitable for an open-source student-facing web app.
5. **Recommended architectural boundary:** Treat NotebookLM as a **companion study environment** rather than a headless backend. Use `notebook.googleapis.com/v1` (with a manual/deep-link fallback for Workspace/Education accounts) to provision class notebooks and ingest materials, **deep-link** students to `https://notebooklm.google.com/notebook/{notebook_id}` for native Studio features, and use **direct Gemini API + File Search** (or BYOK LLM) for any in-app custom tutoring, rubric-aligned practice, or spaced-repetition state that Subject Tutor owns directly.

---

## 1. Consumer NotebookLM (Personal Google Accounts)

### 1.1 Web App, Deep Links, and Export/Share Workflows
- **Web surfaces & deep linking**: Hosted at `notebooklm.google.com` / `notebook.google.com`, with individual notebooks addressable at `https://notebooklm.google.com/notebook/{notebook_id}` ([NotebookLM](https://notebooklm.google.com/notebook/), [NotebookLM Help Center](https://support.google.com/notebooklm)).
- **Sharing**: Personal (`@gmail.com`) accounts support link-based sharing, including *"Anyone with a link"* and public sharing for viewing outputs, chatting, or listening to Audio Overviews ([Google Blog](https://blog.google/), [NotebookLM Help Center](https://support.google.com/notebooklm)).
- **Export workflows**:
  - Study guides, briefing docs, and saved notes can be exported from the Studio panel to **Google Docs** ([NotebookLM Help Center](https://support.google.com/notebooklm)).
  - **Flashcards** can be exported as **CSV** files from the UI ([NotebookLM Help Center](https://support.google.com/notebooklm)).

### 1.2 Official Consumer API: Gemini Notebook API (`notebook.googleapis.com`)
Google provides an official **Gemini Notebook API** in **Public Preview** ([Google for Developers — Gemini Notebook API](https://developers.google.com/notebook)):
- **Base REST endpoint**: `https://notebook.googleapis.com/v1`
- **Official MCP endpoint**: `https://notebook.googleapis.com/mcp` (Streamable HTTP / JSON-RPC 2.0 for MCP-compatible agents and IDEs)
- **Pricing**: Free during Public Preview; capacity scales with the user's consumer plan (Free, Google AI Plus, Pro, Ultra).
- **Supported operations**:
  - **Notebooks (`v1/notebooks`)**: `GET` (list/get), `POST` (create), `PATCH`/`PUT` (update metadata such as `displayName`).
  - **Sources (`v1/notebooks/{notebook}/sources`)**: `GET` (list/get), `POST` (create/upload) — supports web URLs, YouTube URLs, plain text, Markdown, and file uploads (PDF, DOCX, PPTX, audio, images).
- **What is NOT exposed in REST**: No endpoints for Q&A chat/RAG queries, Audio Overviews, Study Guides, Mind Maps, Flashcards, or Quizzes.

#### Auth, Account Restrictions & Quotas (Public Preview)
- **Personal accounts only**: Requests authenticated with Google Workspace (including Education) accounts fail with `403 PERMISSION_DENIED` ([Google for Developers — Gemini Notebook API](https://developers.google.com/notebook)).
- **First-login prerequisite**: The user must have signed into the NotebookLM web UI at least once; otherwise `CreateNotebook` returns `404 NOT_FOUND` ([Google for Developers — Gemini Notebook API](https://developers.google.com/notebook)).
- **OAuth 2.0 required (no API keys)**: Requests must include a Bearer token and `x-goog-user-project: <PROJECT_ID>` header.
  - Scopes: `https://www.googleapis.com/auth/notebook` (read/write), `https://www.googleapis.com/auth/notebook.readonly` (read-only).
- **Rate limits**:
  - *Per-project*: 100 RPM reads (`GetNotebook`, `ListNotebooks`, `GetSource`, `ListSources`), 100 RPM writes (`CreateNotebook`, `UpdateNotebook`, `CreateSource`, `UploadSource`).
  - *Per-user*: `CreateSource` 20 RPM, `UploadSource` 20 uploads/min, other methods 60 RPM. Returns `429 RESOURCE_EXHAUSTED` on limit breach.
- **Content & tier limits** ([Google for Developers — Gemini Notebook API](https://developers.google.com/notebook), [NotebookLM Help Center](https://support.google.com/notebooklm)):
  - *Individual source*: max **500,000 words**, **200 MiB** file upload (`UploadSource`), **1 MB** inline text payload, **500 characters** for display names. Copy-protected/encrypted PDFs cannot be imported.
  - *Free*: 100 notebooks / 50 sources per notebook.
  - *Google AI Plus*: 200 notebooks / 100 sources per notebook.
  - *Google AI Pro*: 500 notebooks / 300 sources per notebook.
  - *Google AI Ultra*: 500 notebooks / 600 sources per notebook.

### 1.3 Unofficial APIs, MCP Servers, and Chrome Extensions (ToS & Risks)
- **Mechanism**: Community tools (e.g., `notebooklm-mcp`, Playwright/Patchright browser-automation wrappers, and importer Chrome extensions) reverse-engineer internal RPCs or harvest browser session cookies/tokens to automate consumer accounts.
- **Risks & Terms of Service**:
  - **ToS violation**: Google's Terms of Service and Generative AI Prohibited Use Policies prohibit automated scraping, unapproved automated clients, and bypassing intended interfaces ([Google Terms of Service](https://policies.google.com/terms), [Generative AI Prohibited Use Policy](https://policies.google.com/terms/generative-ai/use-policy)).
  - **Credential exposure**: Requires persisting raw session cookies/tokens locally or server-side, bypassing OAuth consent boundaries.
  - **Fragility & account bans**: Internal endpoints break without notice on UI updates, and automated traffic patterns risk triggering abuse detection and account suspension.
- **Conclusion**: Unofficial wrappers and cookie-scraping extensions must **not** be used in Subject Tutor.

---

## 2. Google Workspace & NotebookLM Enterprise APIs

### 2.1 Architecture & Endpoints
NotebookLM Enterprise (now part of **Gemini Enterprise / Gemini Notebook for business**) is exposed through Google Cloud's **Discovery Engine API** ([Google Cloud — NotebookLM Enterprise / Discovery Engine](https://cloud.google.com/)):
- **Service endpoint**: `discoveryengine.googleapis.com` (and multi-regional endpoints such as `discoveryengine.us.rep.googleapis.com` for data residency).
- **Protobuf / RPC package**: `google.cloud.notebooklm.v1alpha`.
- **Resource path**: `projects/{project}/locations/{location}/notebooks/{notebook}`.

### 2.2 Pricing & Licensing
- **Billing model**: Billed via a Google Cloud Billing account attached to a GCP project ([Google Cloud](https://cloud.google.com/)).
- **Pricing & minimums**: Listed at **\$9 USD per license per month** (following a 30-day trial), with a **minimum of 15 licenses** (up to 5,000 licenses per subscription block) — a minimum commitment of ~\$135/month ([Google Cloud](https://cloud.google.com/)).
- **Admin provisioning**: Managed in Google Cloud Console by *Cloud NotebookLM Admin* / *Gemini Enterprise Admin* roles; licenses can auto-assign on user sign-in.

### 2.3 Auth, OAuth Scopes, and IAM
- **Identity**: Requires Cloud Identity or Workforce Identity Federation (OIDC / SAML 2.0 providers such as Microsoft Entra ID, Okta, Ping) ([Google Cloud](https://cloud.google.com/)).
- **OAuth scopes**:
  - `https://www.googleapis.com/auth/cloud-platform`
  - `https://www.googleapis.com/auth/discoveryengine.readwrite`
  - `https://www.googleapis.com/auth/discoveryengine.serving.readwrite`
- **IAM roles & permissions**:
  - Roles: `roles/discoveryengine.notebookLmUser`, `roles/discoveryengine.notebookLmOwner`.
  - Granular permissions include `discoveryengine.notebooks.create/get/list/interactSources` and `discoveryengine.audioOverviews.create/delete/get`.

### 2.4 Exposed Capabilities vs. UI-Only Boundaries
- **Programmatically exposed (`v1alpha`)**:
  - `NotebookService`: `create`, `get`, `list`, `batchDelete`, `share`, `listRecentlyViewed`.
  - `SourceService` (`notebooks.sources`): `batchCreate`, `batchDelete`, `get`.
  - `AudioOverviewService` (`notebooks.audioOverviews`): `CreateAudioOverview` (`POST`), `DeleteAudioOverview` (`DELETE`).
  - `DiscoverSourcesService`: Asynchronous background source discovery jobs.
  - `LabelService`: Resource labeling.
- **Not exposed via API (critical gaps)**:
  - **No chat/query/RAG endpoint**: `notebooks.get` returns only metadata and source identifiers; there is no public API to submit a chat prompt, query the RAG index, or extract chunked source text ([Google Cloud](https://cloud.google.com/)).
  - **Studio study tools are UI-only**: Study Guides, Mind Maps, Flashcards, Quizzes, Briefing Docs, FAQs, and Video Overviews cannot be generated or retrieved via the Enterprise API.
- **Workspace sharing & customization constraints**:
  - Sharing in Workspace/Education accounts is restricted to the **same organization/domain** by default; public ("anyone with a link") sharing is disabled to prevent data leaks, and DLP policies may block exporting to personal Google Docs ([Google Support](https://support.google.com/)).
  - Customizing chat persona ("Configure Chat") in early enterprise builds had tighter input limits (e.g., 500 characters).

### 2.5 Alternative Google Developer Route: Gemini API + File Search
For applications that need **programmatic RAG with inline citations** (custom Q&A, rubric-aligned tutoring, structured quiz generation), Google directs developers to the **Gemini API with File Search** ([Google AI for Developers](https://ai.google.dev/)):
- Supports programmatic file ingestion (up to 100 MB), chunking, vector indexing, and grounded responses with inline citations/page numbers.
- Does **not** include NotebookLM's Studio UI outputs (Audio Overviews, Mind Maps, interactive Flashcards).

---

## 3. Native NotebookLM Study Features: API vs. UI Matrix

| Feature | Description | Consumer API (`notebook.googleapis.com/v1`) | Enterprise API (`discoveryengine.googleapis.com/v1alpha`) | UI / Export Availability |
| :--- | :--- | :--- | :--- | :--- |
| **Notebooks & Sources** | Create notebooks; ingest PDFs, Docs, URLs, YouTube, Markdown, audio | **Yes** (`notebooks`, `sources`) | **Yes** (`NotebookService`, `SourceService`) | Full UI; 50–600 sources/notebook by tier; 500k words / 200 MiB max per source |
| **Audio Overviews** | AI-hosted podcast-style audio discussions (brief, deep dive, critique, debate) | **No** (UI-only) | **Yes** (`CreateAudioOverview`, `DeleteAudioOverview`) | Full UI; compute-metered rolling quotas; "Generate Later" queue |
| **Q&A Chat w/ Citations** | Source-grounded chat over toggled sources; "Configure Chat" persona | **No** in REST (UI-only) | **No** (UI-only) | Full UI; ~50 daily queries on standard free tier |
| **Study Guides / Briefing Docs / FAQs / Timelines** | Structured review docs, glossaries, sample questions, summaries | **No** (UI-only) | **No** (UI-only) | Full UI; exportable to Google Docs |
| **Mind Maps** | Interactive branching concept diagrams; clicking nodes prompts chat | **No** (UI-only) | **No** (UI-only) | Full UI only |
| **Flashcards** | Interactive decks with difficulty levels, "Got it!"/"Missed it!" tracking, hints, "Explain" | **No** (UI-only) | **No** (UI-only) | Full UI; exportable as **CSV** |
| **Quizzes** | Multiple-choice / short-answer active recall with citations | **No** (UI-only) | **No** (UI-only) | Full UI only |
| **Video Overviews / Slide Decks / Data Tables** | Visual/tabular Studio outputs | **No** (UI-only) | **No** (UI-only) | Full UI only |

---

## 4. Integration Implications for Subject Tutor

1. **Do not build on Enterprise APIs for MVP**: The 15-seat minimum (\$9/user/month) and Workspace/Cloud Identity requirements make NotebookLM Enterprise impractical for an open-source, student-facing web app.
2. **Use `notebook.googleapis.com/v1` for provisioning, with a graceful fallback**:
   - Students with personal `@gmail.com` accounts can authorize Subject Tutor via OAuth 2.0 (`notebook` scope) to auto-create class notebooks and push assigned readings/lectures (up to 50 sources on Free tier).
   - Students using `.edu` / Google Workspace accounts will hit `403 PERMISSION_DENIED` on the Public Preview API and must be offered a fallback (e.g., manual upload / deep-link workflow).
   - All users must have opened NotebookLM at least once (`404 NOT_FOUND` otherwise).
3. **Deep-link for native Studio features**: Because Audio Overviews, Mind Maps, Flashcards, Quizzes, and NotebookLM's native grounded Chat are UI-only for consumer accounts, Subject Tutor should link directly to `https://notebooklm.google.com/notebook/{id}` rather than attempting to proxy or scrape them.
4. **Own class-specific customization outside NotebookLM**: Any features requiring programmatic inference (e.g., custom tutor personas, syllabus/rubric-aware study plans, in-app spaced repetition, or adaptive quizzing) should use **Gemini API + File Search** (or a configurable LLM provider) on the same class materials, while treating NotebookLM as a zero-cost, high-value companion studio.
