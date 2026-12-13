---
trigger: glob
globs: "**/*.rb"
description: "Prefer attr_accessor and accessor calls over bare instance variables"
---

Read and write state through accessors. A typo in `@title` or `@titel =` silently returns `nil` or creates a new instance variable. A typo in `title` or `self.title =` raises `NoMethodError`.

Declare `attr_accessor`. Use `attr_reader` or `attr_writer` only when the other side is a custom getter or setter. Inside that custom method, read or assign the instance variable directly so the accessor does not recurse. We never need to define `attr_accessor` as private: `send` and `instance_variable_set` can reach the variable either way.

Instance variables are fine for memoization.

```ruby
# ❌ BAD
class Lesson
  attr_reader :title

  def initialize(title)
    @titel = title
  end

  def label
    @title
  end
end

# ✅ GOOD
class Lesson
  attr_accessor :title

  def initialize(title)
    self.title = title
  end

  def label
    title
  end
end

# ✅ GOOD — custom setter, so the reader stays attr_reader
class Lesson
  attr_reader :title

  def title=(value)
    @title = value.to_s.strip
  end
end

# ✅ GOOD — memoization
attr_writer :items

def items
  @items ||= load_items
end
```
