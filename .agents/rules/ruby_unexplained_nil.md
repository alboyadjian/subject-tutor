---
trigger: glob
globs: "**/*.rb"
description: "Do not hide a nil until its cause is known"
---

Do not add `&.` or `.compact` until you know why the value is nil.

On an optional `belongs_to` whose target has a `default_scope`, nil means either an empty foreign key or a real row the scope filtered out (archived, draft, deactivated). Skipping the row drops a live record from a total. Ask which cause is in play. When it is the scope, lift the scope instead of skipping the row. An adjacent `.compact` on the same relation shows the omission was unintentional, not that skipping is the right behavior.
