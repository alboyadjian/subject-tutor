---
trigger: glob
globs: "**/*.rb"
description: "Do not wrap a single call in a private method used once"
---

Do not add a `private def` that only forwards one call and is used once. Inline it. Extract when the call is reused in two or more places, or when the extraction clarifies a long public method.
