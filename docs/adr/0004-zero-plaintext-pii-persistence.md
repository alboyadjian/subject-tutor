# ADR 4: Persist zero plaintext student names or emails at rest

- **Author**: Contributors
- **Status**: Accepted
- **Type**: Architectural Decision

## Context

Subject Tutor's users are Year 7 students (~11–12 years old) in Brazil signing in with school Google Workspace accounts. Storing children's full names and email addresses across DynamoDB items, S3 metadata, **Feedback reports**, backups, or LLM prompts creates unnecessary privacy exposure under Brazil's LGPD rules for children and adolescents.

At the same time, the app still needs four operational capabilities:
- greeting the signed-in student by name in the UI
- restricting sign-in to allowlisted operator emails and verified school Google Workspace domains (`*@<domain>`) so uninvited visitors cannot spend the shared operator Gemini API quota
- letting the operator recognize repeat reporters in the **Triage queue**
- honoring a parent's right-to-be-forgotten request when given only the student's email address

Whether students could use their school Google Workspace accounts at all depended on whether the school's Workspace configuration permitted third-party Google OAuth sign-in (`openid email profile`).

## Decision

We will store zero plaintext student names, email addresses, or allowlisted domain names in DynamoDB, S3, logs, or LLM requests. Accounts will be keyed by Google's immutable OIDC `sub` identifier, `display_name` will live solely in the student's signed browser session cookie, database records will carry only a disambiguated initials tag (`AB`, `AB2`), and allowlist and erasure lookups will use keyed `HMAC-SHA256` digests.

Prerequisites:
- a dedicated SSM `SecureString` pepper (`/<project>/<env>/email-hmac-secret`) provisioned by Terraform and populated by the operator
- an AWS KMS customer-managed key (`alias/<project>-<env>-byok`) for envelope encryption of parent **BYOK** keys
- a gitignored local allowlist seed file (`localdocs/oauth_allowlist.txt`) synced to DynamoDB via `bin/admin allow sync`

A live OAuth probe on the `dev` stack ([issue #14](https://github.com/alboyadjian/subject-tutor/issues/14)) confirmed that school Google Workspace student accounts complete standard Google OAuth 2.0 login (`openid email profile`) and return `sub`, verified `email`, `name`, and `hd` claims without requiring personal Gmail accounts.

1. Every student account is keyed in DynamoDB and S3 by `account_id = "google_#{sub}"`, using Google's 21-digit OIDC `sub` claim, which never changes even if a student's email address or display name is renamed.
2. During `/api/oauth/callback`, the app requires `email_verified == true` and checks `HMAC-SHA256(email_hmac_secret, lowercase_email)` against `ALLOWLIST.email_hmacs` and `HMAC-SHA256(email_hmac_secret, lowercase_domain)` against `ALLOWLIST.domain_hmacs` (`PK = META, SK = ALLOWLIST`). Unlisted accounts are rejected before any `STUDENT#` item is written.
3. On successful login, `display_name` (from Google's `name` claim) is written exclusively into the signed, `HttpOnly` `Rack::Session::Cookie` so the UI header can greet the student without persisting their name on the server.
4. On first login, the app derives first and last initials from the OIDC name fields and atomically increments `PK = META, SK = INITIALS#<initials>`, assigning `"AB"` to count `1`, `"AB2"` to count `2`, and so on. Only that `student_tag` is stored on `STUDENT#<account_id> / PROFILE` and on authenticated **Feedback reports** (`FEEDBACK#<feedback_id>`).
5. First login also writes an O(1) lookup item (`PK = EMAIL_HMAC#<hmac>, SK = ACCOUNT` → `account_id`). When a parent requests deletion by email, `bin/admin erase-student <email|student_tag|account_id>` computes the same HMAC to locate `account_id`, deletes the student's `BYOK` item, `SUBJECT#` items, `USAGE#` counters, owned `MODULE#` partitions, all S3 objects under `students/<account_id>/`, `EMAIL_HMAC#`, and `PROFILE`, and anonymizes their **Feedback reports** via `GSI2` (`accountId = "[erased]"`, `studentTag = "[erased]"`).
6. Parent **BYOK** keys are encrypted via AWS KMS with `encryption_context: { "account_id" => account_id }` so ciphertext cannot be transplanted across accounts, and BYOK form inputs carry `type="password"` and `data-feedback-redact` so `Screen context` capture skips them.
7. A public `GET /privacy` page written at an **11-year-old reading level** explains what is saved, what stays in the browser cookie, what is sent to the AI, and how erasure works. Code drift against `/privacy` is blocked by [`docs/agents/privacy.md`](../agents/privacy.md) and an automated `privacy_contract_spec` test that rejects plaintext PII keys in DynamoDB writers and checks declared cookies, `localStorage` keys, table entities, and external endpoints against rendered `GET /privacy`.

## Consequences

A full DynamoDB table dump, S3 bucket listing, or LLM prompt log contains **zero** plaintext student names, **zero** plaintext email addresses, and **zero** plaintext **BYOK** keys.

### Positive
- Children's names and school email addresses never sit at rest in live database tables or DynamoDB point-in-time recovery backups.
- Supporting both exact-email HMACs and `*@<domain>` Workspace domain HMACs lets the operator onboard an entire school domain plus specific operator accounts without exposing either in DynamoDB or version control.
- Separating `email-hmac-secret` from `SESSION_SECRET` lets the operator rotate cookie-signing secrets at any time without breaking allowlist checks or parent-email erasure lookups.

### Negative
- Operators cannot list or search plaintext student emails from DynamoDB; `bin/feedback` and `bin/admin` identify students only by `student_tag` (`AB`, `AB2`) or `account_id`, and looking up an account by email requires supplying the exact email address to `bin/admin`.
- Because `display_name` lives only in the browser cookie, server-side CLI tools never display a student's full name.

## Alternatives Considered

**Store `email` and `display_name` on `STUDENT#<account_id> / PROFILE` and scrub them when an erasure request arrives.** Rejected. Plaintext names and school emails would remain in live tables and encrypted backups indefinitely for every student whose parent never files an erasure request, and future features could accidentally log or join those fields.

**Discard email digests completely after the OAuth callback.** Rejected. Two students can share the initials `AB` (`AB` and `AB2`); without `EMAIL_HMAC#<hmac>`, an operator receiving a parent's deletion request for `student@school.example.org` could not deterministically identify which `account_id` to erase.

## Resources

- [Issue #7: Design auth, persistence, and privacy model](https://github.com/alboyadjian/subject-tutor/issues/7)
- [Issue #13: Define policy for third-party material licensing and synthetic test fixtures](https://github.com/alboyadjian/subject-tutor/issues/13)
- [Issue #14: Verify whether school Google Workspace student accounts can sign in via Google OAuth](https://github.com/alboyadjian/subject-tutor/issues/14)
- [Issue #15: Design student feedback reports, screen context capture, and triage queue](https://github.com/alboyadjian/subject-tutor/issues/15)
- [`docs/agents/privacy.md`](../agents/privacy.md)

## Revision History

- 2026-12-13: Initial accepted decision.
