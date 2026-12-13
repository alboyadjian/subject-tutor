---
trigger: glob
globs: "**/*.rb, **/*.rake, **/*.html.erb"
description: "Break wrapped Ruby calls so each argument is on its own line inside the parens"
---

When a method or macro call does not fit on one line, end the first line at the opening parenthesis. Put each argument on its own line, indented one level, and put the closing parenthesis on its own line. Do not align later lines with the first argument, and do not leave more than one argument on a line.

Calls that fit on one line stay on one line.

```ruby
# ❌ BAD — continuation lines align with the first argument, and several kwargs share a line
create(:activity_revision_time_estimate, activity:, cms_revision_id: 10,
                                         estimate_seconds: 180,
                                         observed_median_seconds: 60, observed_p75_seconds: 180, source: 'observed')

# ✅ GOOD — one argument per line; opening and closing parens are on their own lines
create(
  :activity_revision_time_estimate,
  activity:,
  cms_revision_id: 10,
  estimate_seconds: 180,
  observed_median_seconds: 60,
  observed_p75_seconds: 180,
  source: 'observed'
)
```
