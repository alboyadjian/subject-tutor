---
trigger: glob
globs: "**/*.js, **/*.vue"
description: "JSDoc @return, @private, and specific types"
---

`@return` not `@returns`; omit for void. `@private` on internal helpers. Prefer `Array<T>`, `Object<string, T>`, or typedefs over `Object`/`Array`. A type used in more than one file goes in `types.js` and is imported.
