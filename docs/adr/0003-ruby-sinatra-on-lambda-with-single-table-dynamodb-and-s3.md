# ADR 3: Run Ruby Sinatra on AWS Lambda with single-table DynamoDB and private S3

- **Author**: Contributors
- **Status**: Accepted
- **Type**: Architectural Decision

## Context

Subject Tutor serves irregular after-school study traffic, accepts multi-megabyte **Material** uploads (up to **~20 MB** slide decks), runs **30–90 second** multimodal ingestion passes, and is operated by a solo maintainer who wants near-zero idle AWS cost and no public admin web surface.

Two AWS limits shape the design on serverless infrastructure:
- API Gateway HTTP API (v2) enforces a **10 MB** request payload cap and a hard **30-second** integration timeout.
- DynamoDB enforces a **400 KB** item size limit.

At the same time, we want an effortless path to move the web app to an always-on container (such as ECS Fargate running Puma) later if sustained student concurrency or native PDF rasterization makes Lambda a poor fit.

## Decision

We will build Subject Tutor as a server-rendered **Ruby 3.4 + Sinatra 4 + ERB** application deployed as an `arm64` `.zip` package on **AWS Lambda** (`ruby3.4` runtime on Amazon Linux 2023) behind **API Gateway HTTP API (v2)**, storing structured state in a single `PAY_PER_REQUEST` **DynamoDB** table and large files in a private **S3** bucket. Background ingestion will dispatch through a `SubjectTutor::Jobs::Runner` adapter so the Rack app stays portable to ECS Fargate.

Prerequisites:
- Terragrunt/Terraform stack in `infrastructure/stacks/` provisioning the HTTP API, Lambda shell (`lifecycle.ignore_changes` on code attributes), DynamoDB table, private S3 bucket, KMS key, and SSM parameters
- Docker locally to build `linux/arm64` Ruby gems inside `public.ecr.aws/sam/build-ruby3.4:latest` during `bin/deploy`

1. Sinatra owns the study-loop state machine, DynamoDB persistence, and LLM calls, rendering ERB Turn Cards with `kramdown` GFM Markdown and browser KaTeX math. Progressive-enhancement `fetch` handlers submit individual study turns, poll ingestion status, and post write-only **Feedback reports** (`POST /feedback`).
2. Structured entities (`META`, `EMAIL_HMAC#`, `STUDENT#`, `MODULE#`, and `FEEDBACK#`) share one `PAY_PER_REQUEST` DynamoDB table with `PK`/`SK`, two global secondary indexes (`GSI1` and `GSI2`), point-in-time recovery, server-side encryption, and `ttl` expiry on usage counters.
3. Raw uploaded **Materials**, `bundle.json` Normalized Source Bundles, and extracted `.webp` figures live in the private S3 bucket under `students/<account_id>/modules/<module_id>/`. The browser uploads raw files straight to S3 via presigned PUT URLs and loads visual figures via short-lived presigned GET URLs, bypassing API Gateway's 10 MB payload limit and DynamoDB's 400 KB item cap.
4. Interactive study turns run synchronously within API Gateway's 30-second timeout, while multi-file ingestion dispatches through `SubjectTutor::Jobs::Runner`. On Lambda, the `:lambda_self` backend marks the **Learning module** `ingesting` and fires an asynchronous `InvocationType: "Event"` call against the same function — configured with a **180-second** timeout — while the UI polls `GET /modules/:id/status`. In local development or a future Puma container, `:inline` and `:puma_thread` run the job without calling Lambda APIs.
5. Operator workflows (`bin/admin` for allowlist management and student erasure; `bin/feedback` for the **Triage queue**) run from the maintainer's workstation against DynamoDB and S3 over AWS IAM, exposing zero admin HTTP endpoints.
6. Local development (`bin/dev`) runs `rackup` against LocalStack (`DynamoDB`, `S3`, `KMS`) with a `/dev/login` fake-student picker guarded to refuse execution unless `RACK_ENV=development`, `AWS_LAMBDA_FUNCTION_NAME` is unset, and the AWS endpoint host is `localhost` or `127.0.0.1`.

## Consequences

Idle monthly compute and database cost stays near **\$0**, app routes and maintainer CLIs share one small Ruby codebase, and moving from Lambda to ECS Fargate requires swapping only the entrypoint (`puma` vs Rack adapter) and the `Jobs::Runner` backend.

### Positive
- Presigned S3 uploads and downloads handle 20 MB slide decks and dozens of `.webp` figures cleanly without passing binary payloads through API Gateway or Lambda memory on web turns.
- Separating Terraform infrastructure ownership from `bin/deploy` code updates lets application deploys ship in seconds without fighting Terraform state.
- Zero admin HTTP endpoints eliminates an entire class of privilege-escalation bugs on the public web app.

### Negative
- Every synchronous study turn (including **Capstone** evaluation) must complete inside API Gateway HTTP API's **30-second** cutoff, requiring bounded prompt sizes and fast default models.
- API Gateway HTTP API v2 places incoming cookies in `event["cookies"]` rather than the `Cookie` header and expects `Set-Cookie` values in the response `cookies` array, requiring explicit translation in the Lambda Rack adapter so OAuth `state` cookies survive redirects ([issue #14](https://github.com/alboyadjian/subject-tutor/issues/14)).

## Alternatives Considered

**Run an always-on ECS Fargate or App Runner container from day one.** Rejected for MVP. Always-on containers and load balancers carry fixed monthly baseline charges regardless of student usage. Keeping Sinatra as a standard Rack app with `Jobs::Runner` preserves Fargate as a drop-in upgrade if sustained concurrency later justifies fixed compute.

**Provision a second worker Lambda and SQS queue for ingestion.** Rejected for MVP. Asynchronous self-invocation reuses the single Lambda artifact and IAM role, avoiding extra queue, dead-letter, and multi-function deploy plumbing at MVP scale.

**Build a client-side SPA backed by RDS Postgres.** Rejected. Managed Postgres adds fixed idle cost and connection-pooling complexity on Lambda, while an SPA duplicates turn-progression state that server-rendered ERB handles directly.

## Resources

- [Issue #5: Design the learning module data model](https://github.com/alboyadjian/subject-tutor/issues/5)
- [Issue #6: Design the student study workflow and UX](https://github.com/alboyadjian/subject-tutor/issues/6)
- [Issue #8: Choose tech stack and deployment model](https://github.com/alboyadjian/subject-tutor/issues/8)
- [Issue #14: Verify whether school Google Workspace student accounts can sign in via Google OAuth](https://github.com/alboyadjian/subject-tutor/issues/14)
- [Issue #15: Design student feedback reports, screen context capture, and triage queue](https://github.com/alboyadjian/subject-tutor/issues/15)

## Revision History

- 2026-12-13: Initial accepted decision.
