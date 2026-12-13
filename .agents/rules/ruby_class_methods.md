---
trigger: glob
globs: "**/*.rb, **/*.erb"
description: "Group Ruby class methods in class << self and mark helpers with private def"
---

Group class methods in `class << self`. Mark helpers with `private def`. Do not use `def self.` or `private_class_method`.

```ruby
# ❌ BAD
class SchoolIndexQuery
  def self.decorate(hits)
    hits.map { |hit| decorate_hit(hit) }
  end

  def self.decorate_hit(hit)
    hit
  end
  private_class_method :decorate_hit
end

# ✅ GOOD
class SchoolIndexQuery
  class << self
    def decorate(hits)
      hits.map { |hit| decorate_hit(hit) }
    end

    private def decorate_hit(hit)
      hit
    end
  end
end
```
