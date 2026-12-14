# Privacy Policy & Data-Handling Contract

Subject Tutor serves Year 7 students (~11–12 years old). The public `/privacy` page (linked from `/login` and the every-screen footer) is a live contract written so an **11-year-old student can read and understand it directly** — short sentences, plain everyday words, zero dense legalese, with any technical detail (such as encryption or hashed lookups) explained simply alongside what it means for the student.

**Every code or infrastructure change that alters what data is collected, stored, cached in the browser, sent to third parties, or erased must update `/privacy` (preserving its 11-year-old reading level and updating its effective date) in the same change.**

## Triggers requiring a `/privacy` review and update

Check and update `/privacy` whenever a change touches any of these six surfaces:

1. **Auth & identity**: OAuth scopes, OIDC claims read at login, or allowlist fields.
2. **Browser storage**: cookies (names, contents, TTL, flags) or `localStorage` / `sessionStorage` keys.
3. **Server persistence**: DynamoDB item types or attributes, S3 object prefixes or metadata, CloudWatch log fields, or TTL durations.
4. **Third-party transmissions**: LLM provider payloads (default operator provider or **BYOK** providers) or any new external API.
5. **Feedback capture**: `Screen context` collection rules, redaction attributes (`[data-feedback-redact]`), or payload caps.
6. **Retention & erasure**: `web/bin/admin erase-student` behaviour, S3/DynamoDB deletion scope, or anonymization sentinels.

## Architectural invariants

Keep code aligned with the commitments `/privacy` makes:

- **Zero plaintext names or emails at rest**:
  - Persist account identity strictly as `google_<sub>` (`account_id`), a disambiguated initials tag (`AB`, `AB2`, …) on `PROFILE` and `FEEDBACK#` items, and `HMAC-SHA256` digests for allowlist checks (both exact emails and verified `*@<domain>` Workspace domains) and parent-requested erasure lookups.
  - Keep real allowlist seed entries exclusively in gitignored local files (such as `localdocs/oauth_allowlist.txt`), never in versioned files or public issues.
  - Keep `display_name` strictly inside the signed, `HttpOnly` `Rack::Session::Cookie` so the UI can greet the student without writing their name to DynamoDB or S3.
- **Zero student PII in LLM calls**: send only anonymized course **Materials**, **Concept map** context, and study-turn text/images to Gemini or **BYOK** providers.
- **KMS-bound BYOK secrets**: encrypt parent **BYOK** keys with AWS KMS using `encryption_context: { "account_id" => account_id }`, store only ciphertext + last-4 hint, and mark key inputs `type="password"` + `data-feedback-redact`.
- **Complete right-to-be-forgotten (`web/bin/admin erase-student`)**: given an email, `student_tag`, or `account_id`, delete the student's `BYOK` item, `SUBJECT#` items, `USAGE#` counters, owned `MODULE#` partitions, all S3 objects under `students/<account_id>/`, `EMAIL_HMAC#` lookup, and `PROFILE`, and anonymize `FEEDBACK#` items via `GSI2` (`accountId = "[erased]"`, `studentTag = "[erased]"`).

## Automated drift guard (`web/spec/models/privacy_contract_spec.rb`)

Maintain an automated privacy contract test ([`web/spec/models/privacy_contract_spec.rb`](../../web/spec/models/privacy_contract_spec.rb), manifest in [`web/models/privacy_contract.rb`](../../web/models/privacy_contract.rb), writer guard in [`web/services/pii_guard.rb`](../../web/services/pii_guard.rb)) that goes **red** when code drifts from `/privacy`:

- Assert DynamoDB store writers reject plaintext PII attributes (`email`, `name`, `display_name`, `given_name`, `family_name`).
- Maintain a machine-checked manifest of cookies, `localStorage` keys, persisted DynamoDB entity families, and external service endpoints, and assert `GET /privacy` renders each declared disclosure.

## Completion criterion

A change touching any trigger surface above is complete only when `/privacy`, its effective date, `web/bin/admin erase-student` (if new stored state was added), and the privacy contract test are all updated and passing together.
