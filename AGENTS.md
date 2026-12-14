# Subject Tutor

Lightweight open-source web application helping Year 7 students internalize core concepts and disciplinary skills from their assigned class materials through an adaptive diagnostic → gap-filling → explain-it-back capstone loop.

## Rules

- **Anonymize people**: Omit real people's names from generated code, comments, and documentation. Refer to people writing code as *authors* or *contributors*, and anonymize named students (e.g., `Student A`).

## Documentation & `docs/agents/`

Keep `AGENTS.md` lean: inline only rules needed on every task, and place detailed or branch-specific reference in `docs/agents/<topic>.md`. Reference files in `docs/agents/` are loaded on demand through the context pointers below rather than kept in always-loaded context.

When adding a file to `docs/agents/`, add a pointer here that front-loads the topic and states the specific task or branch that triggers reading it.

## Context pointers

- **Local environment (`AGENTS.local.md`)**: if [`AGENTS.local.md`](AGENTS.local.md) exists, read it before running shell commands, Ruby/Node tools, LocalStack, or deploys.
- **Web application (`web/`)**: read [`docs/agents/web-development.md`](docs/agents/web-development.md) when working on Ruby, ERB, JS, RSpec, RuboCop/ESLint, LocalStack (`web/bin/dev`, `web/bin/admin`), or Lambda deploys (`web/bin/deploy`).
- **Infrastructure (Terraform/Terragrunt)**: read [`infrastructure/README.md`](infrastructure/README.md) before changing anything under `infrastructure/`. Account-specific values go only in unversioned `config.local.yaml` files.
- **Privacy policy & data handling**: read [`docs/agents/privacy.md`](docs/agents/privacy.md) whenever touching auth, cookies or `localStorage`, DynamoDB/S3 schemas, external API payloads, feedback capture, or data erasure.
- **Source material derivation**: read [`docs/agents/source-material.md`](docs/agents/source-material.md) when turning textbooks or other class materials (including AnyFlip flipbooks) into study outlines.
- **Authoring `docs/agents/`**: read [`docs/agents/README.md`](docs/agents/README.md) when creating a new reference doc or deciding whether detail belongs in `AGENTS.md` or `docs/agents/`.

## Agent skills

### Issue tracker

Issues and specs for this repo live as GitHub issues (`alboyadjian/subject-tutor`). See `docs/agents/issue-tracker.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` and `docs/adr/` at the repo root, created lazily). See `docs/agents/domain.md`.
