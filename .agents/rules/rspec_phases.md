---
trigger: glob
globs: "**/*_spec.rb"
description: "Separate RSpec setup, action, and expectation with one blank line"
---

Put exactly one blank line between setup, action, and expectation. Do not put a blank line between single-line statements within one of those phases, except where required to separate adjacent multi-line statements or blocks (see `ruby_multiline_block_separation.md`).
