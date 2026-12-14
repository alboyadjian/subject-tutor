---
name: triage-feedback
description: Triage unaddressed student Feedback reports from the private DynamoDB queue. Use when pulling unaddressed reports, clustering duplicates, promoting anonymized GitHub issues, or resolving and dismissing queue items via web/bin/feedback.
---

# Triage Feedback

Work through the private **Triage queue** with the operator, turning unaddressed **Feedback reports** into anonymized GitHub issues, direct fixes, or clean dismissals.

## Steps

1. **Confirm the target environment and pull `unaddressed` reports.**
   Check with the operator whether to target local LocalStack (`--local`) or a deployed environment (`--env <env>`), then run:
   ```sh
   web/bin/feedback [--local | --env <env>] list --status unaddressed
   ```
   _Done when:_ the full `unaddressed` list is visible (or confirmed empty).

2. **Inspect each report and cluster related items.**
   Run `web/bin/feedback [--local | --env <env>] show <feedback_id>` for each item. Group duplicates or shared root causes together, and classify each cluster as:
   - **Actionable** (new bug/UX gap → `promote`, or matches an existing open issue → `resolve --issue <n>`)
   - **Duplicate** (`dismiss --reason duplicate`)
   - **Noise** (`dismiss --reason noise`)
   - **Noted** (`dismiss --reason noted`)
   _Done when:_ every `feedback_id` from step 1 has a classification and proposed action.

3. **Draft proposed transitions for operator approval.**
   Present the grouped clusters and proposed `promote` / `resolve` / `dismiss` commands to the operator. For every `promote` draft, apply the **Publication boundary** below before proposing `--title` and `--summary`.
   _Done when:_ the operator approves the proposed transitions (or edits the summaries).

4. **Execute approved transitions and verify the queue.**
   Run the approved `web/bin/feedback` commands:
   ```sh
   web/bin/feedback [--local | --env <env>] promote <feedback_id> --title "..." --summary "..."
   web/bin/feedback [--local | --env <env>] resolve <feedback_id> --issue <n> --note "..."
   web/bin/feedback [--local | --env <env>] dismiss <feedback_id> --reason <duplicate|noise|noted> --note "..."
   ```
   Then re-run `web/bin/feedback [--local | --env <env>] list --status unaddressed`.
   _Done when:_ every handled `feedback_id` has transitioned out of `unaddressed`.

## Publication boundary

Raw student prose and raw **Screen context** stay inside private IAM-gated DynamoDB behind `feedback_id`. When drafting a public GitHub issue (`promote`) or commit:

- Write an anonymized structural summary in your own words: failure mode, route pattern (with IDs replaced by `:id`), `appVersion`, and the `feedback_id` pointer so a maintainer with IAM access can inspect `web/bin/feedback show <feedback_id>`.
- Keep student tags, names, verbatim student messages, raw `Screen context` dumps, and verbatim classroom source material out of public issues and commits (see `AGENTS.md` anonymization rules).
