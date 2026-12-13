---
trigger: glob
globs: "**/*.rb, **/*.erb"
description: "Alphabetize hash keys, call-site kwargs, and multi-arg calls; signatures put required kwargs first"
---

Alphabetize hash keys, call-site kwargs, and arguments to calls like `attr_accessor`. Consider the same order for a single-line call with three or more arguments. Keep a logical dependency in order (`course:` before `section:`).

Method signatures: required kwargs first (alpha), then optional kwargs (alpha).
