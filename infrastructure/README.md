# Infrastructure

Terraform code for the Subject Tutor AWS infrastructure, wrapped with [Terragrunt](https://terragrunt.gruntwork.io/) so the same code deploys to separate `dev` and `prod` environments.

Everything account-specific (AWS profile, account ID, S3 bucket names, domains, URLs) lives in unversioned `config.local.yaml` files. A fresh clone contains no one's account details. Each contributor supplies their own.

## Layout

```
infrastructure/
├── deployments/                  # Per-environment Terragrunt configuration
│   ├── root.hcl                  # Shared config: backend, provider, config merging
│   ├── config.yaml               # Versioned settings for all environments
│   ├── config.local.yaml.example # Template for your account-specific settings
│   ├── dev/
│   │   ├── config.yaml           # Versioned dev settings
│   │   └── terragrunt.hcl        # Deploys stacks/ to dev
│   └── prod/
│       ├── config.yaml
│       └── terragrunt.hcl
├── stacks/                       # Terraform resources
│   ├── main.tf
│   ├── outputs.tf
│   └── variables.tf
└── scripts/
    └── bootstrap-state.sh        # One-time creation of the state bucket and lock table
```

Each environment directory under `deployments/` (`dev/`, `prod/`) deploys the Terraform module in `stacks/` with that environment's merged configuration.

### Configuration merging

`root.hcl` reads YAML from `deployments/` and `deployments/<environment>/`. At each level it reads `config.yaml` and then `config.local.yaml`. Deeper files override shallower ones, and a local file overrides the versioned file at the same level. For `deployments/dev/`, the order is:

1. `deployments/config.yaml`
2. `deployments/config.local.yaml`
3. `deployments/dev/config.yaml`
4. `deployments/dev/config.local.yaml`

Every merged key is passed to the stack as a Terraform input variable. The stack only receives the keys it declares in `stacks/variables.tf`.

| Key | Required | Where | Purpose |
|---|---|---|---|
| `project` | yes | `config.yaml` | Resource name prefix and `Project` tag |
| `aws_region` | yes | `config.yaml` | Region for resources and, by default, state |
| `state_bucket` | yes | `config.local.yaml` | S3 bucket that holds Terraform state |
| `lock_table` | yes | `config.local.yaml` | DynamoDB table for state locking |
| `aws_profile` | no | `config.local.yaml` | AWS CLI profile. Omit it to use the default credential chain. |
| `aws_account_id` | no | `config.local.yaml` | Guard: Terraform refuses to run against any other account |
| `state_region` | no | `config.local.yaml` | State bucket region, if it differs from `aws_region` |
| `hosted_zone_domain` | no | `<env>/config.local.yaml` | Creates a Route 53 public hosted zone for a delegated subdomain (e.g. `subject-tutor.example.com`) and outputs its 4 `NS` servers |
| `route53_zone_id` | no | `<env>/config.local.yaml` | Existing Route 53 hosted zone ID to create records in when the zone was created in another environment |
| `domain_name` | no | `<env>/config.local.yaml` | Custom domain for the environment (`dev.subject-tutor.example.com`, `www.subject-tutor.example.com`, or the delegated zone apex `subject-tutor.example.com`). Omit to use the default API Gateway URL without DNS |
| `tags` | no | either | Extra tags applied to every resource |
| `environment` | no | `<env>/config.yaml` | Defaults to the environment directory name |

## Prerequisites

- An AWS account and an IAM identity that can create S3, DynamoDB and application resources
- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html), with a profile configured (`aws configure --profile <name>`, `aws configure sso`, or `aws login`)
- [Terraform](https://developer.hashicorp.com/terraform/install) 1.8.2 (exact version pinned in `deployments/root.hcl`)
- [Terragrunt](https://terragrunt.gruntwork.io/docs/getting-started/install/) 0.57 or later

Check that your profile works:

```sh
aws sts get-caller-identity --profile <your-profile>
```

## First-time setup

Run all commands from `infrastructure/`.

1. Create your local config:

   ```sh
   cp deployments/config.local.yaml.example deployments/config.local.yaml
   ```

   Edit it and set `aws_profile`, `aws_account_id`, `state_bucket` and `lock_table`. S3 bucket names are global across all AWS accounts, so include something unique, such as your account ID: `subject-tutor-tfstate-<account-id>`.

2. Optional: to put `prod` in a different AWS account from `dev`, create `deployments/prod/config.local.yaml` and override `aws_profile`, `aws_account_id`, `state_bucket` and `lock_table` there. If dev and prod share one account, they also share the state bucket, because state keys (`dev/terraform.tfstate`, `prod/terraform.tfstate`) are already separated by environment path.

3. Create the state bucket and lock table, once per environment:

   ```sh
   scripts/bootstrap-state.sh dev
   scripts/bootstrap-state.sh prod
   ```

   The script uses the AWS CLI with the values from your config files. It creates a versioned, encrypted S3 bucket that blocks public access and requires TLS, plus a pay-per-request DynamoDB lock table. It is safe to re-run. If both environments point at the same bucket and table, the second run changes nothing.

4. Initialize and plan an environment:

   ```sh
   cd deployments/dev
   terragrunt init
   terragrunt plan
   ```

## Day-to-day use

Plan or apply an environment:

```sh
cd deployments/dev
terragrunt plan
terragrunt apply
```

To switch to production, run the same commands from `deployments/prod`.

> [!WARNING]
> Read the plan output before every apply, especially in `prod`. Note which resources it creates, changes or destroys.

Never run `terraform` directly inside `stacks/`. Terragrunt generates the backend and provider configuration for each environment. Plain `terraform` would run without them.

## Custom domain & Route 53 subdomain delegation (optional)

You can develop and deploy without configuring DNS: when `domain_name` is omitted, the stack uses the default API Gateway HTTPS endpoint.

When you want a custom domain under a parent domain you control (for example, delegating `subject-tutor.example.com` from `example.com` to Route 53):

1. **Create the hosted zone in Terraform:** create `deployments/dev/config.local.yaml` (unversioned) and set `hosted_zone_domain`:

   ```yaml
   ---
   hosted_zone_domain: "subject-tutor.example.com"
   # Wait to set domain_name until after step 3 if you want ACM DNS validation
   # to complete immediately, or set it now:
   # domain_name: "dev.subject-tutor.example.com"
   ```

2. **Apply to provision the Route 53 zone and get its name servers:**

   ```sh
   cd deployments/dev
   terragrunt apply
   ```

   Terraform outputs `route53_name_servers` (4 AWS name servers) and `route53_zone_id`.

3. **Delegate the subdomain at your parent domain's DNS provider:** in the DNS settings for `example.com`, create an `NS` record for the subdomain host (`subject-tutor`) pointing to the 4 servers in `route53_name_servers`.

   Verify delegation has propagated:

   ```sh
   dig NS subject-tutor.example.com +short
   ```

4. **Enable environment domains:**
   - **Dev (`deployments/dev/config.local.yaml`):**
     ```yaml
     ---
     hosted_zone_domain: "subject-tutor.example.com"
     domain_name: "dev.subject-tutor.example.com"
     ```
   - **Prod (`deployments/prod/config.local.yaml`):** reuse the zone created in step 2 by passing its `route53_zone_id`. Because Route 53 supports `A` and `AAAA` Alias records at the zone apex, `prod` can use either `www.subject-tutor.example.com` or the root of the delegated zone (`subject-tutor.example.com`) with no subdomain prefix:
     ```yaml
     ---
     route53_zone_id: "Z0123456789ABCDEFGHIJ"
     domain_name: "subject-tutor.example.com" # or "www.subject-tutor.example.com"
     ```

## Adding infrastructure

- **Resources:** add `.tf` files to `stacks/`. Prefix resource names with `local.name_prefix` (`subject-tutor-dev`, `subject-tutor-prod`) so environments in the same account don't collide.
- **Settings:** declare a variable in `stacks/variables.tf`. If the value is the same for everyone who clones the repo, add it to a `config.yaml`. If it is account-specific (domain names, URLs, certificate ARNs, hosted zone IDs, bucket names), add it to your `config.local.yaml` and document it in `deployments/config.local.yaml.example`.
- **Secrets:** don't put them in config files, versioned or local. Store them in SSM Parameter Store or Secrets Manager and reference them by name.

### Stack gotchas

- **DynamoDB keys (`stacks/dynamodb.tf`):** AWS provider `6.75.0` emits a deprecation warning on `hash_key`/`range_key` but rejects `key_schema` blocks on `aws_dynamodb_table`; keep `hash_key`/`range_key`.
- **Lambda self-invoke IAM (`stacks/iam.tf`):** build the `lambda:InvokeFunction` ARN from `region`, `account_id`, and `local.name_prefix` rather than `aws_lambda_function.app.arn` to avoid a Terraform dependency cycle.
- **S3 versioning & Lambda deploy lifecycle (`stacks/s3.tf`, `stacks/lambda.tf`):** the materials bucket omits versioning intentionally so right-to-be-forgotten `s3:DeleteObject` leaves no prior versions behind, and `aws_lambda_function.app` keeps `handler` and `environment[0].variables["APP_VERSION"]` in `lifecycle.ignore_changes` so `terragrunt apply` does not revert code deployed by `web/bin/deploy`.

Commit the `.terraform.lock.hcl` files in every environment directory (`deployments/dev/`, `deployments/prod/`). `deployments/root.hcl` pins exact Terraform CLI and provider versions and passes `-lockfile=readonly` to `terraform init`, so `init` fails closed if a provider is missing from the lockfile or a checksum changes. When intentionally adding or bumping a provider in `deployments/root.hcl`, update the multi-platform lockfile across environments with:

```sh
terragrunt providers lock \
  -platform=darwin_amd64 \
  -platform=darwin_arm64 \
  -platform=linux_amd64 \
  -platform=linux_arm64
```

## Troubleshooting

### `NoCredentialProviders` or `no valid providers in chain`

If your profile was created with `aws login`, `~/.aws/config` contains a `login_session` line. The AWS CLI understands it, but Terragrunt and Terraform's S3 backend may not. Add a second profile to `~/.aws/config` that gets its credentials from the CLI:

```ini
[profile subject-tutor]
region = us-east-1
credential_process = aws configure export-credentials --profile <your-login-profile> --format process
```

Then set `aws_profile: "subject-tutor"` in `deployments/config.local.yaml`. When the login session expires, run `aws login --profile <your-login-profile>` again.

## Tearing down

```sh
cd deployments/dev
terragrunt destroy
```

`destroy` leaves the state bucket and lock table in place. To remove them as well, empty the bucket (including all object versions) and then delete the bucket and table with the AWS CLI or console.
