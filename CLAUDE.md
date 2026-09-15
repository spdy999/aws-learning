# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Purpose

Learning repo for AWS services using Terraform + GitHub Actions. Each top-level directory covers one AWS service.

## Repository layout

```
aws-learning/
├── modules/              # Shared module library, referenced as ../../modules/<name>
│   ├── vpc/                        # generic: private subnets by default, no NAT
│   ├── vpc-interface-endpoint/     # generic: any service via service_name
│   ├── kms-key/                    # generic: composable key policy
│   ├── s3-bucket/                  # generic: PAB, SSE, versioning, expiry, policy
│   ├── bedrock-guardrail/
│   ├── bedrock-invoke-policy/
│   └── bedrock-invocation-logging/
├── bedrock/
│   ├── app/              # guardrail.py (ApplyGuardrail), invoke.py (Converse)
│   └── terraform/        # root config + kodekloud.tfvars, eu-residency.tfvars
├── fargate/
│   ├── app/              # Dockerized app (nginx serving static HTML)
│   └── terraform/
├── nat-gateway/terraform/
├── vpc/terraform/
└── .github/workflows/
```

## Adding a new AWS service

Create a new top-level directory (e.g. `lambda/`, `rds/`) with the same pattern:
- `<service>/app/` — sample application code
- `<service>/terraform/` — root config, composing `../../modules/*` where useful
- `.github/workflows/deploy-<service>.yml` — CI/CD pipeline

Put anything service-agnostic in `modules/` rather than inside a service
directory. Bedrock-specific modules are named with a `bedrock-` prefix; the rest
are reusable as-is.

## Terraform

**State backends are not uniform.** Only `fargate/` uses the partial S3 backend.
`bedrock/`, `vpc/`, and `nat-gateway/` use `backend "local"`, since the
KodeKloud account is wiped between sessions and there is nothing worth keeping.

Known bug: `.github/workflows/deploy-vpc.yml` passes `-backend-config` to a
local backend, which cannot work.

```bash
# fargate — partial S3 backend, bucket injected at init time
aws s3 mb s3://<your-bucket> --region us-east-1
cd fargate/terraform
terraform init \
  -backend-config="bucket=<your-bucket>" \
  -backend-config="key=fargate/terraform.tfstate" \
  -backend-config="region=us-east-1"
terraform apply -var="image_tag=latest"

# bedrock — local state, config selected by tfvars file
cd bedrock/terraform
terraform init
terraform apply -var-file=kodekloud.tfvars     # playground-safe
terraform apply -var-file=eu-residency.tfvars  # needs a real account
```

Prefer `-var-file=` over repeated `-var` flags. Both bedrock tfvars files are
tracked (gitignore-negated) because they hold feature flags, not secrets.

## GitHub Actions secrets and variables

Set these in **Settings > Secrets and variables > Actions**:

| Name | Type | Description |
|------|------|-------------|
| `AWS_ACCESS_KEY_ID` | Secret | KodeKloud AWS key |
| `AWS_SECRET_ACCESS_KEY` | Secret | KodeKloud AWS secret |
| `AWS_SESSION_TOKEN` | Secret | KodeKloud session token (temp credentials) |
| `TF_STATE_BUCKET` | Variable | S3 bucket name for Terraform state |

The pipeline triggers on pushes to `main` that touch `fargate/**`. It can also be run manually from the Actions tab with an optional `destroy=true` input to tear everything down.

## KodeKloud constraints

- Uses the **default VPC** (no VPC creation needed)
- `assign_public_ip = true` on the ECS service avoids needing a NAT gateway
- Credentials are **temporary** — update `AWS_SESSION_TOKEN` in GitHub secrets each KodeKloud session
- `force_delete = true` on the ECR repo enables clean `terraform destroy`

### IAM is heavily restricted

Measured against account `639493421714`. Each of these was found by an apply
failing, and each has a corresponding variable in `bedrock/terraform`:

| Denied | Effect | Variable |
|---|---|---|
| `bedrock:InvokeModel` | No model call works, any region, any model | — |
| `iam:AttachUserPolicy` | Org SCP `p-c59a0kba`; cannot self-grant | `attach_invoke_policy_to_caller` |
| `iam:TagPolicy` | `CreatePolicy` fails if `tags` is present | `tag_iam_policy` |
| `iam:CreatePolicyVersion` | Policies cannot be updated | `policy_name_suffix` |
| `iam:DeletePolicy` | Nor replaced — IAM is create-only | `policy_name_suffix` |

To change a policy: `terraform state rm module.invoke_policy.aws_iam_policy.this`,
then bump `policy_name_suffix`.

Credentials cannot live in `aws-vault` — it runs `GetSessionToken` on top of
static keys, which fails against an existing session token. Use a plain
`[kk-lab]` profile in `~/.aws/credentials` carrying `aws_session_token`.

### Bedrock invocation logging is an account singleton

The lab account already has one configured. Applying yours replaces it, and
destroying yours turns account-wide logging off. Always run bedrock with
`enable_invocation_logging = false` here — `kodekloud.tfvars` sets it.

## Finding the running container's public IP

After deploy, the task IP is not in Terraform outputs (it's assigned at runtime). To find it:

```bash
# 1. Get the task ARN
aws ecs list-tasks --cluster hello-fargate --region us-east-1

# 2. Get the ENI attachment
aws ecs describe-tasks --cluster hello-fargate --tasks <task-arn> --region us-east-1

# 3. Get the public IP from the ENI
aws ec2 describe-network-interfaces --network-interface-ids <eni-id> --region us-east-1 \
  --query 'NetworkInterfaces[0].Association.PublicIp' --output text
```
