---
trigger: glob
globs: "**/*.rb"
description: "Merge consecutive guard clauses"
---

Merge consecutive `next if` or `return if` guards with `||`. Combine two early returns of the same value into one `unless a && b`, with the enabling condition first. Split the line when it would pass about 80 characters.
