---
trigger: glob
globs: "**/*.rb, **/*.js, **/*.vue, **/*.erb, **/*.css, **/*.scss"
description: "Names say what the thing is without reading the body"
---

A name conveys purpose without reading the body. Do not use a generic name: `data`, `item`, `object`/`obj`, `value`, `result`, `temp`/`tmp`, `manager`, `handler`, `processor`, `helper`, `util`, `service`, `info`, `details`, `params`, `options`, `config`, `settings`, `record`, `model`, `entity`, `resource`, `list`, `array`, `collection`, `set`, `count`, `number`, `amount`, `total`, `status`, `state`, `flag`, `bool`. Constants follow the same rule (`MAX_SUBMISSIONS_PER_ASSIGNMENT`, not `MAX_COUNT`).

A generic name is fine for a short-block iterator (`users.each { |user| }`), for math (`reduce { |sum, value| }`), or when the type is obvious from context.

Standard boundary names dictated by external protocols or SDKs (such as DynamoDB `*_item`, HTTP API Gateway `statusCode`, or Rack `headers`/`status`) or explicitly specified by project ADRs and issue specs (such as `Config`, `SubjectTutor::AwsHandler`, or `ensure_local_resources!`) are permitted at those boundaries; keep the ban strict for all internal locals, private helpers, custom domain classes, and constants.
