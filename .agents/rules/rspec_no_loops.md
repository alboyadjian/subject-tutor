---
trigger: glob
globs: "**/*_spec.rb"
description: "Do not loop RSpec expectations or a short list of examples"
---

Do not iterate to repeat expectations. Do not loop to generate `it` blocks for a short fixed list. Write those examples out. Generate examples in a loop only for a long list that behaves the same way.
