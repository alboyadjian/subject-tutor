# Root Terragrunt configuration. Every environment includes this file.
#
# Layout: deployments/<environment>/terragrunt.hcl deploys stacks/.
#
# Configuration is merged from YAML files in deployments/ and
# deployments/<environment>/, deeper files overriding shallower ones:
#   config.yaml        versioned, shared by everyone who clones the repo
#   config.local.yaml  unversioned, account-specific (profile, bucket names, domains)
# Every merged key is passed to the stack as an input variable.

terraform_version_constraint  = "= 1.8.2"
terragrunt_version_constraint = ">= 0.57.0"

locals {
  root_dir        = get_parent_terragrunt_dir()
  unit_path       = path_relative_to_include()
  path_components = compact(split("/", local.unit_path))

  config_dirs = [
    for i in range(0, length(local.path_components) + 1) :
    join("/", concat([local.root_dir], slice(local.path_components, 0, i)))
  ]
  config_paths = flatten([
    for dir in local.config_dirs : ["${dir}/config.yaml", "${dir}/config.local.yaml"]
  ])
  configs = merge([
    for path in local.config_paths : yamldecode(file(path)) if fileexists(path)
  ]...)

  environment = try(local.configs.environment, local.path_components[0])
  region      = try(local.configs.aws_region, "")
  profile     = try(local.configs.aws_profile, "")
  account_id  = try(tostring(local.configs.aws_account_id), "")

  # Fail early with a readable message when account-specific config is missing.
  required_keys = ["project", "aws_region", "state_bucket", "lock_table"]
  missing_keys  = [for k in local.required_keys : k if try(local.configs[k], "") == ""]
  check_config = length(local.missing_keys) == 0 ? true : file(
    "ERROR: missing config keys [${join(", ", local.missing_keys)}]. Copy deployments/config.local.yaml.example to deployments/config.local.yaml and fill it in. See infrastructure/README.md."
  )

  default_tags = merge(
    {
      Project     = try(local.configs.project, "")
      Environment = local.environment
      ManagedBy   = "terraform"
    },
    try(local.configs.tags, {})
  )
}

terraform {
  # The double slash copies all of infrastructure/ into the Terragrunt cache, so
  # stacks/ can reference any future sibling directories with relative paths.
  source = "${local.root_dir}/..//stacks"

  extra_arguments "retry_lock" {
    commands  = get_terraform_commands_that_need_locking()
    arguments = ["-lock-timeout=10m"]
  }

  extra_arguments "lockfile_readonly" {
    commands  = ["init"]
    arguments = ["-lockfile=readonly"]
  }
}

remote_state {
  backend = "s3"
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
  config = merge(
    {
      bucket                = local.configs.state_bucket
      dynamodb_table        = local.configs.lock_table
      key                   = "${local.unit_path}/terraform.tfstate"
      region                = try(local.configs.state_region, local.region)
      encrypt               = true
      disable_bucket_update = true
    },
    local.profile == "" ? {} : { profile = local.profile }
  )
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    terraform {
      required_version = "= 1.8.2"

      required_providers {
        aws = {
          source  = "hashicorp/aws"
          version = "= 6.75.0"
        }
        archive = {
          source  = "hashicorp/archive"
          version = "= 2.8.1"
        }
      }
    }

    provider "aws" {
      region = "${local.region}"
    %{~if local.profile != ""}
      profile = "${local.profile}"
    %{~endif}
    %{~if local.account_id != ""}
      allowed_account_ids = ["${local.account_id}"]
    %{~endif}

      default_tags {
        tags = ${jsonencode(local.default_tags)}
      }
    }
  EOF
}

inputs = merge(local.configs, {
  environment = local.environment
  aws_region  = local.region
})
