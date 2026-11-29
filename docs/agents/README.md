# `docs/agents/`

Detailed reference documents for AI agents working on this repository. Files here are disclosed reference: they stay out of context until a pointer in `AGENTS.md` triggers reading them.

## What belongs here

- Architecture, NotebookLM integration details, and class-customization domain rules.
- Subsystem conventions, workflows, and gotchas that only apply to specific tasks.

Keep environment facts discoverable from config files and directory listings out of docs.

## Adding a doc

1. Create `docs/agents/<topic>.md` with one cohesive topic per file.
2. Add a context pointer in `AGENTS.md` under `## Context pointers`:
   - Front-load the leading topic word.
   - Name the concrete task or branch that triggers reading it.
   - Keep each pointer to one line.
