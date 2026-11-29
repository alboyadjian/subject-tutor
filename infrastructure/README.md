# Infrastructure

Terraform code for the Subject Tutor AWS infrastructure, wrapped with [Terragrunt](https://terragrunt.gruntwork.io/) so the same code deploys to separate `dev` and `prod` environments.

Everything account-specific (AWS profile, account ID, S3 bucket names, domains, URLs) lives in unversioned `config.local.yaml` files. A fresh clone contains no one's account details. Each contributor supplies their own.

## Layout

```
infrastructure/
├── deployments/                  # What gets deployed where (Terragrunt)
│   ├── root.hcl                  # Shared config: backend, provider, config merging
│   ├── config.yaml               # Versioned settings for all environments
│   ├── config.local.yaml.example # Template for your account-specific settings
│   ├── dev/
│   │   ├── config.yaml           # Versioned dev settings
│   │   └── app/terragrunt.hcl    # Deploys stacks/app to dev
│   └── prod/
│       ├── config.yaml
│       └── app/terragrunt.hcl
├── stacks/                       # What gets deployed (plain Terraform modules)
│   └── app/
└── scripts/
    └── bootstrap-state.sh        # One-time creation of the state bucket and lock table
```

A directory `deployments/<environment>/<stack>/` containing a `terragrunt.hcl` deploys `stacks/<stack>/` to that environment. If the directory doesn't exist, the stack isn't deployed there.

### Configuration merging

`root.hcl` reads YAML from every directory between `deployments/` and the unit being deployed. At each level it reads `config.yaml` and then `config.local.yaml`. Deeper files override shallower ones, and a local file overrides the versioned file at the same level. For `deployments/dev/app/`, the order is:

1. `deployments/config.yaml`
2. `deployments/config.local.yaml`
3. `deployments/dev/config.yaml`
4. `deployments/dev/config.local.yaml`
5. `deployments/dev/app/config.yaml`
6. `deployments/dev/app/config.local.yaml`

Every merged key is passed to the stack as a Terraform input variable. A stack only receives the keys it declares in `variables.tf`.

| Key | Required | Where | Purpose |
|---|---|---|---|
| `project` | yes | `config.yaml` | Resource name prefix and `Project` tag |
| `aws_region` | yes | `config.yaml` | Region for resources and, by default, state |
| `state_bucket` | yes | `config.local.yaml` | S3 bucket that holds Terraform state |
| `lock_table` | yes | `config.local.yaml` | DynamoDB table for state locking |
| `aws_profile` | no | `config.local.yaml` | AWS CLI profile. Omit it to use the default credential chain. |
| `aws_account_id` | no | `config.local.yaml` | Guard: Terraform refuses to run against any other account |
| `state_region` | no | `config.local.yaml` | State bucket region, if it differs from `aws_region` |
| `tags` | no | either | Extra tags applied to every resource |
| `environment` | no | `<env>/config.yaml` | Defaults to the environment directory name |

## Prerequisites

- An AWS account and an IAM identity that can create S3, DynamoDB and application resources
- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html), with a profile configured (`aws configure --profile <name>`, `aws configure sso`, or `aws login`)
- [Terraform](https://developer.hashicorp.com/terraform/install) 1.6 or later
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

2. Optional: to put `prod` in a different AWS account from `dev`, create `deployments/prod/config.local.yaml` and override `aws_profile`, `aws_account_id`, `state_bucket` and `lock_table` there. If dev and prod share one account, they also share the state bucket, because state keys are already separated by environment path.

3. Create the state bucket and lock table, once per environment:

   ```sh
   scripts/bootstrap-state.sh dev
   scripts/bootstrap-state.sh prod
   ```

   The script uses the AWS CLI with the values from your config files. It creates a versioned, encrypted S3 bucket that blocks public access and requires TLS, plus a pay-per-request DynamoDB lock table. It is safe to re-run. If both environments point at the same bucket and table, the second run changes nothing.

4. Initialize and plan an environment:

   ```sh
   cd deployments/dev
   terragrunt run-all init
   terragrunt run-all plan
   ```

## Day-to-day use

Plan or apply a single stack in one environment:

```sh
cd deployments/dev/app
terragrunt plan
terragrunt apply
```

Plan or apply every stack in an environment:

```sh
cd deployments/dev
terragrunt run-all plan
terragrunt run-all apply
```

> [!WARNING]
> Read the plan output before every apply, especially in `prod`. Note which resources it creates, changes or destroys.

> [!NOTE]
> Terragrunt 0.80 and later replaced `run-all <command>` with `run --all <command>`. Use whichever form your installed version supports.

Never run `terraform` directly inside `stacks/`. Terragrunt generates the backend and provider configuration for each environment. Plain `terraform` would run without them.

## Adding infrastructure

- **Resources for an existing stack:** add `.tf` files to `stacks/<stack>/`. Prefix names with `local.name_prefix` (`subject-tutor-dev`, `subject-tutor-prod`) so environments in the same account don't collide.
- **A new stack:** create `stacks/<new-stack>/` with its own `variables.tf`. Then create `deployments/<env>/<new-stack>/terragrunt.hcl` in each environment that should receive it, copying `deployments/dev/app/terragrunt.hcl`. To make one stack depend on another's outputs, use a Terragrunt [`dependency`](https://terragrunt.gruntwork.io/docs/reference/config-blocks-and-attributes/#dependency) block.
- **A new setting:** declare a variable in the stack. If the value is the same for everyone who clones the repo, add it to a `config.yaml`. If it is account-specific (domain names, URLs, certificate ARNs, hosted zone IDs, bucket names), add it to your `config.local.yaml` and document it in `deployments/config.local.yaml.example`.
- **Secrets:** don't put them in config files, versioned or local. Store them in SSM Parameter Store or Secrets Manager and reference them by name.

Commit the `.terraform.lock.hcl` files that `init` creates in the deployment directories. They pin provider versions for everyone.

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
terragrunt run-all destroy
```

`destroy` leaves the state bucket and lock table in place. To remove them as well, empty the bucket (including all object versions) and then delete the bucket and table with the AWS CLI or console.
