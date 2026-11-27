# Subject Tutor

Lightweight web application helping students study assigned class materials. Integrates with NotebookLM to leverage its native features while adding customization features tailored to individual classes.

## Rules

- **Anonymize people**: Omit real people's names from generated code, comments, and documentation. Refer to people writing code as *authors* or *contributors*, and anonymize named students (e.g., `Student A`).

## Documentation & `agent_docs/`

Keep `AGENTS.md` lean: inline only rules needed on every task, and place detailed or branch-specific reference in `agent_docs/<topic>.md`. Reference files in `agent_docs/` are loaded on demand through the context pointers below rather than kept in always-loaded context.

When adding a file to `agent_docs/`, add a pointer here that front-loads the topic and states the specific task or branch that triggers reading it.

## Context pointers

- **Authoring `agent_docs/`**: read [`agent_docs/README.md`](agent_docs/README.md) when creating a new reference doc or deciding whether detail belongs in `AGENTS.md` or `agent_docs/`.
