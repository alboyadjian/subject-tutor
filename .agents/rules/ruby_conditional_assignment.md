---
trigger: glob
globs: "**/*.rb, **/*.erb"
description: "Strongly recommend one-line Ruby conditional assignments"
---

Strongly recommend a one-line ternary for a conditional assignment, to avoid the hanging indent of a multi-line `if` after `=`. When a branch does not fit on that line, recommend extracting it into a private method. This is a preference, not a required change.

```ruby
# ❌
@lesson_ids ||= if program.spr?
                  tasks.map(&:lesson_id).uniq
                else
                  tasks.map(&:id)
                end

# ✅ fits on one line
@lesson_ids ||= program.spr? ? tasks.map(&:lesson_id).uniq : tasks.map(&:id)

# ✅ a branch does not fit, so extract it
@totals ||= program.spr? ? strand_totals : lesson_totals

private def strand_totals
  vocabulary_scope.group(:strand_id).distinct.count(:dictionary_entry_ids)
end
```
