---
trigger: glob
globs: "**/*.rb, **/*.erb"
description: "Use Ruby shorthand hash keys when key and variable names match"
---

Prefer `{ foo: }` and `create(:x, school:)` when the key and the variable name match.

Do not use the shorthand when the names differ (`{ user: current_user }`) or when the value is not a bare variable (`{ count: items.size }`).
