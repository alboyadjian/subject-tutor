---
trigger: glob
globs: "**/*.rb"
description: "Build a Set with tap for several sources and merge for one array"
---

Build a `Set` from several sources with `Set.new.tap`. Use safe navigation on a nil-able enumerable. Use `@ivar ||=` when the set is stable.

A single `set.merge(array)` is enough for one known Array.
