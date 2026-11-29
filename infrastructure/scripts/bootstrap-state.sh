#!/usr/bin/env bash
# Creates the S3 bucket and DynamoDB table that hold Terraform state for an
# environment. Safe to re-run: existing resources are left in place and their
# security settings are re-applied.
#
# Usage: scripts/bootstrap-state.sh <environment>
#
# Reads aws_profile, aws_region, state_region, aws_account_id, state_bucket and
# lock_table from the same config files Terragrunt merges:
#   deployments/config.yaml
#   deployments/config.local.yaml
#   deployments/<environment>/config.yaml
#   deployments/<environment>/config.local.yaml
# Only flat `key: value` lines are read.

set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <environment>" >&2
  exit 1
fi

env_name="$1"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
deployments_dir="$script_dir/../deployments"

if [[ ! -d "$deployments_dir/$env_name" ]]; then
  echo "No such environment: deployments/$env_name" >&2
  exit 1
fi

config_files=(
  "$deployments_dir/config.yaml"
  "$deployments_dir/config.local.yaml"
  "$deployments_dir/$env_name/config.yaml"
  "$deployments_dir/$env_name/config.local.yaml"
)

# Prints the value of a top-level key; deeper files win.
config_value() {
  local key="$1" value="" file line
  for file in "${config_files[@]}"; do
    [[ -f "$file" ]] || continue
    line="$(grep -E "^${key}:" "$file" | tail -n 1 || true)"
    [[ -n "$line" ]] || continue
    line="${line#*:}"
    line="${line%%#*}"
    line="$(echo "$line" | sed -E 's/^[[:space:]]*["'\'']?//; s/["'\'']?[[:space:]]*$//')"
    [[ -n "$line" ]] && value="$line"
  done
  echo "$value"
}

profile="$(config_value aws_profile)"
region="$(config_value state_region)"
[[ -n "$region" ]] || region="$(config_value aws_region)"
account_id="$(config_value aws_account_id)"
bucket="$(config_value state_bucket)"
table="$(config_value lock_table)"

for name in region bucket table; do
  if [[ -z "${!name}" ]]; then
    echo "Missing config value for $name. Copy deployments/config.local.yaml.example to deployments/config.local.yaml and fill it in." >&2
    exit 1
  fi
done

aws_args=(--region "$region")
[[ -n "$profile" ]] && aws_args+=(--profile "$profile")

caller_account="$(aws "${aws_args[@]}" sts get-caller-identity --query Account --output text)"
if [[ -n "$account_id" && "$caller_account" != "$account_id" ]]; then
  echo "Credentials are for account $caller_account but aws_account_id is $account_id." >&2
  exit 1
fi

echo "Environment:   $env_name"
echo "AWS account:   $caller_account"
echo "AWS profile:   ${profile:-<default credential chain>}"
echo "Region:        $region"
echo "State bucket:  $bucket"
echo "Lock table:    $table"
echo

if aws "${aws_args[@]}" s3api head-bucket --bucket "$bucket" >/dev/null 2>&1; then
  echo "Bucket $bucket already exists."
else
  echo "Creating bucket $bucket..."
  if [[ "$region" == "us-east-1" ]]; then
    aws "${aws_args[@]}" s3api create-bucket --bucket "$bucket" >/dev/null
  else
    aws "${aws_args[@]}" s3api create-bucket --bucket "$bucket" \
      --create-bucket-configuration "LocationConstraint=$region" >/dev/null
  fi
  aws "${aws_args[@]}" s3api wait bucket-exists --bucket "$bucket"
fi

echo "Applying bucket versioning, encryption, public access block and TLS-only policy..."
aws "${aws_args[@]}" s3api put-bucket-versioning --bucket "$bucket" \
  --versioning-configuration Status=Enabled
aws "${aws_args[@]}" s3api put-bucket-encryption --bucket "$bucket" \
  --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":true}]}'
aws "${aws_args[@]}" s3api put-public-access-block --bucket "$bucket" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws "${aws_args[@]}" s3api put-bucket-ownership-controls --bucket "$bucket" \
  --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'
aws "${aws_args[@]}" s3api put-bucket-policy --bucket "$bucket" --policy "$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "DenyInsecureTransport",
      "Effect": "Deny",
      "Principal": "*",
      "Action": "s3:*",
      "Resource": ["arn:aws:s3:::$bucket", "arn:aws:s3:::$bucket/*"],
      "Condition": {"Bool": {"aws:SecureTransport": "false"}}
    }
  ]
}
EOF
)"

if aws "${aws_args[@]}" dynamodb describe-table --table-name "$table" >/dev/null 2>&1; then
  echo "Lock table $table already exists."
else
  echo "Creating lock table $table..."
  aws "${aws_args[@]}" dynamodb create-table \
    --table-name "$table" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --sse-specification Enabled=true >/dev/null
  aws "${aws_args[@]}" dynamodb wait table-exists --table-name "$table"
fi

echo
echo "State backend ready for $env_name."
