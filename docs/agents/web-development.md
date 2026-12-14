# Web application development (`web/`)

Conventions, tooling gotchas, and deployment notes for the Ruby 3.4 + Sinatra 4 app under `web/`.

## Bundler & Ruby 3.4 (`cd web`)

- Run `bundle lock --add-platform aarch64-linux` after any `web/Gemfile.lock` update so `web/bin/deploy`'s `linux/arm64` Docker build (`deployment true`) succeeds without mutating the lockfile.

## Namespace & spec layout

- Models (`web/models/`), services (`web/services/`), lib modules (`web/lib/`), and `App` (`web/app.rb`) use top-level constants so `RSpec/SpecFilePathFormat` maps directly to `web/spec/models/`, `web/spec/services/`, `web/spec/lib/`, and `web/spec/app_spec.rb`.
- Keep `SubjectTutor::AwsHandler` namespaced in `web/lambda_handler.rb` (tested in `web/spec/subject_tutor/aws_handler_spec.rb`): `aws_lambda_ric` defines top-level `class LambdaHandler`, and `web/bin/deploy` configures the Lambda handler as `lambda_handler.SubjectTutor::AwsHandler.process`.

## RuboCop, ESLint & Ruby 3.4 gotchas

- Run Ruby checks from `web/`: `bundle exec rubocop` and `bundle exec rspec`.
- Run JS checks from `web/`: `yarn eslint --max-warnings 0 public/javascripts/`. (`web/eslint.config.mjs` itself has a pre-existing `object-curly-spacing` error on line 66, so target `public/javascripts/`.) Load frontend JS with `<script type="module">` to match `sourceType: 'module'`.
- Wrap `s3` / `:s3` / `:list_objects_v2` definitions and symbol literals with `# rubocop:disable Naming/VariableNumber` (plus `Naming/MethodParameterName` on the 2-char `s3:` parameter); omit directives on `store.s3` method calls so `Lint/RedundantCopDisableDirective` stays clean.
- Wrap hash arguments passed to `Struct#new` in explicit `{ ... }` braces; Ruby 3.4 treats bare `'k' => v` pairs as keyword arguments.
- Keep `Store#put_item(record_attributes, extra_arguments = {})` taking a positional options hash (and splatting `**request_payload` into `Aws::DynamoDB::Client`) so bare-hash calls work in Ruby 3.4.
- Keep `AwsHandler.process(event:, **_lambda_metadata)` accepting Lambda's `context:` keyword via `**_lambda_metadata` so `Lint/UnusedMethodArgument` stays clean.

## LocalStack & CLIs

- `./web/bin/dev` checks `http://127.0.0.1:4566/_localstack/health` first and reuses an already-running LocalStack container before falling back to `docker compose up -d`.
- Run `./web/bin/dev --bootstrap-only` to verify idempotent LocalStack DynamoDB, S3, and KMS provisioning without blocking on `rackup`.
- Use `./web/bin/admin --local ...` for local allowlist and erasure commands; outside `--local`, `web/bin/admin` loads `EMAIL_HMAC_SECRET_PARAM` from SSM.

## Deploying (`web/bin/deploy`)

- Builds `linux/arm64` gems inside `public.ecr.aws/sam/build-ruby3.4:latest`, verifies `web/Gemfile.lock` is clean and unchanged, and merges `APP_VERSION` + `BUNDLE_WITHOUT=development:test` into existing Lambda environment variables.
- Test packaging offline with `AWS_PROFILE="" ./web/bin/deploy --dry-run`.
- Add any new dev-only root files inside `web/` to `web/bin/deploy`'s `rsync --exclude` list so they stay out of the Lambda zip.
