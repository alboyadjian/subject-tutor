---
trigger: glob
globs: "**/*_spec.rb"
description: "RSpec example names state the observable outcome"
---

Do not start an `it` description with "should". Name the observable outcome in domain terms, not the internal method. Use "if" or "when" for a scenario. Use plain English with spaces, except when the name is literally a method or attribute (`grade sync`, not `grade_sync`).
