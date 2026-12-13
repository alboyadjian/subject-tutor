---
trigger: glob
globs: "**/*.rb, **/*.js, **/*.vue, **/*.erb, **/*.css, **/*.scss"
description: "Inline a single-use temp and do not repeat the same call"
---

Inline a variable that is used once, or extract a private method when inlining hurts readability. Do not keep the temp.

Call a method once when the same arguments are used twice. Do not thread a value through as a parameter when the callee can compute it.
