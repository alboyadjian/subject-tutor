---
trigger: glob
globs: "**/*_spec.rb"
description: "Extract a repeated RSpec literal into a let"
---

A literal used twice becomes a descriptively named `let` at the lowest level that can see it. A typical miss is `instance_double(Klass, attr: 'X')` paired with `expect(...).to eq('X')`.
