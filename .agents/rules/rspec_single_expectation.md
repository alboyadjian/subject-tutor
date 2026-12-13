---
trigger: glob
globs: "**/*spec.rb"
description: "One expect per RSpec it block"
---

At most one `expect` per `it` block, except in request specs. Compose the assertion (`expect(result.map(&:x)).to eq([...])`) instead of adding a second `expect`.
