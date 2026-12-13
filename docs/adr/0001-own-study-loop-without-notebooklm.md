# ADR 1: Own the study loop on a provider-agnostic LLM layer

- **Author**: Contributors
- **Status**: Accepted
- **Type**: Architectural Decision

## Context

Subject Tutor helps Year 7 students (~11–12 years old) internalize concepts and disciplinary skills from their assigned class **Materials** through an iterative **Diagnostic** → **Gap-filling** → **Capstone** loop. Each phase requires programmatic control over prompts, difficulty stepping, deterministic maths answer checks, and structured rubric evaluation.

We initially planned to build Subject Tutor as a customization wrapper around Google NotebookLM so we could reuse its native study guides, flashcards, and Q&A chat. That approach depended on whether NotebookLM's APIs let an external web app drive study interactions for students signed in with school Google Workspace for Education accounts.

## Decision

We will run every phase of the study loop inside Subject Tutor behind a provider-agnostic `SubjectTutor::LLM::Provider` interface instead of integrating NotebookLM. We will not call NotebookLM APIs or link students out to the NotebookLM web UI during MVP study sessions.

Prerequisites:
- an SSM `SecureString` parameter (`/<project>/<env>/gemini-api-key`) holding the shared operator Gemini API key, provisioned by Terraform and populated by the operator
- atomic daily usage counters in DynamoDB to cap operator-key spend per student and globally

API verification ([issue #3](https://github.com/alboyadjian/subject-tutor/issues/3)) confirmed that neither the consumer Gemini Notebook API nor NotebookLM Enterprise exposes programmatic chat or Studio study-tool endpoints, and that the consumer API rejects Google Workspace for Education accounts with `403 PERMISSION_DENIED`.

1. All AI calls go through `SubjectTutor::LLM::Provider`, which exposes uniform methods for structured JSON completion, text completion, and multimodal visual transcription across pure-Ruby `Net::HTTP` adapters.
2. Student sessions default to Gemini Flash using the shared operator key from SSM Parameter Store. Before invoking the operator key, the app increments atomic daily DynamoDB counters (`PK = STUDENT#<account_id>, SK = USAGE#<yyyy-mm-dd>` and `PK = META, SK = USAGE#<yyyy-mm-dd>`) and halts calls once the daily turn, ingestion, or token budget is reached.
3. Parents may upload an optional per-student **BYOK** key for Gemini, OpenAI, or Anthropic. When a student has an active **BYOK** key, all LLM requests for that student — including one-time **Material** ingestion — run through their configured provider adapter and bypass the shared operator-key quota.

## Consequences

Subject Tutor controls the full **Diagnostic** → **Gap-filling** → **Capstone** state machine in one web app without requiring students to leave the page or maintain a second Google account.

### Positive
- Students sign in directly with their school Google Workspace accounts and complete the entire study loop in one interface.
- Prompts, difficulty transitions, Ruby `Rational` maths verification, and **Capstone** completeness thresholds (`>= 85%` with zero `0.0` core nodes) remain deterministic and testable in our own codebase.
- Parents who want stronger reasoning models or higher daily volume can supply a **BYOK** key across Gemini, OpenAI, or Anthropic without code changes.

### Negative
- The operator pays direct Gemini Flash token costs for students who do not configure a **BYOK** key, requiring strict rate limits and token-efficient ingestion (see [ADR 2](0002-normalize-materials-once-at-ingestion.md)).
- Subject Tutor must build and maintain its own ingestion, **Concept map** synthesis, and exercise-generation prompts rather than delegating study-guide generation to an upstream product.

## Alternatives Considered

**Provision notebooks via `notebook.googleapis.com/v1` and deep-link to the NotebookLM UI.** Rejected. The consumer API returns `403 PERMISSION_DENIED` for Google Workspace and Education accounts, and NotebookLM's flashcards, quizzes, and chat exist only in its web UI. Sending 11-year-olds to a separate app mid-session prevents Subject Tutor from adapting difficulty or scoring **Capstone** explanations.

**Use NotebookLM Enterprise (`discoveryengine.googleapis.com/v1alpha`).** Rejected. Enterprise requires a **15-license minimum at \$9/license/month** (~\$135/month baseline) plus Cloud Identity / Workforce Identity Federation, and still exposes no programmatic Q&A chat, flashcard, or quiz endpoints.

**Use unofficial NotebookLM client libraries or browser automation.** Rejected. Cookie-based wrappers violate Google Terms of Service, require storing user session cookies, and break when NotebookLM's web UI changes.

## Resources

- [Issue #2: Define MVP goals and success criteria](https://github.com/alboyadjian/subject-tutor/issues/2)
- [Issue #3: Research NotebookLM APIs, boundaries, and native features](https://github.com/alboyadjian/subject-tutor/issues/3)
- [Issue #4: Fit NotebookLM native features to MVP goals](https://github.com/alboyadjian/subject-tutor/issues/4)
- [ADR 2: Compile uploaded Materials once at ingestion into a Normalized Source Bundle](0002-normalize-materials-once-at-ingestion.md)

## Revision History

- 2026-12-13: Initial accepted decision.
