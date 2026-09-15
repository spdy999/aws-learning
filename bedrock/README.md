# Amazon Bedrock

Practice lab for Amazon Bedrock on the KodeKloud AWS AI playground.

Terraform provisions the account-level plumbing around Bedrock — invocation
logging, a guardrail, and a least-privilege invoke policy. A small boto3 script
in `app/` calls the model through the Converse API.

---

## What Terraform cannot do

**Model access is console-only.** Before anything here will return a response,
open the Bedrock console → **Model access** → request access for the model you
plan to call. There is no API or Terraform resource for this step, and the
request is per-account and per-region. Until it is granted, every invoke fails
with `AccessDeniedException`.

---

## What gets created

| Resource | Why |
|---|---|
| CloudWatch log group `/aws/bedrock/<project>/invocations` | Prompt and response pairs |
| S3 bucket `<project>-invocation-logs-<account-id>` | Same logs plus any payload too large for CloudWatch |
| IAM role `<project>-invocation-logging` | Role Bedrock assumes to deliver those logs |
| `aws_bedrock_model_invocation_logging_configuration` | Turns logging on |
| Guardrail + published version | Content filters, one denied topic, PII masking |
| IAM policy `<project>-invoke` | `InvokeModel` / `Converse` scoped to one model ARN, region-pinned, guardrail-required |
| KMS CMK + alias | Encrypts the invocation logs, rotation on |
| VPC + interface endpoint (optional) | Private path to `bedrock-runtime` over PrivateLink |

### The three conditions on the invoke policy

```json
"Condition": { "StringEquals": {
  "aws:RequestedRegion": "eu-central-1",
  "bedrock:GuardrailIdentifier": "arn:aws:bedrock:...:guardrail/abc123:1"
}}
```

- **`aws:RequestedRegion`** — the data-residency control. The credential cannot
  call Bedrock outside `allowed_regions` no matter how the SDK is configured.
- **`bedrock:GuardrailIdentifier`** — forces every call to carry the guardrail.
  The key is only present when the caller passes `guardrailConfig`, and
  `StringEquals` against an absent key is false, so an unguarded call fails to
  match the Allow and hits the implicit deny. The value ends in `:<version>`,
  pinning callers to the published version so Draft edits cannot reach them.
- **`aws:SourceVpce`** — optional, ties the credential to the interface
  endpoint, so a leaked key is useless from the open internet.

Plus an explicit `Deny` on inference profile ARNs. Cross-region inference
profiles route to other regions for capacity and silently break residency. Note
the ARN shapes differ — a profile carries an account ID, a foundation model does
not:

```
arn:aws:bedrock:us-east-1::foundation-model/amazon.nova-lite-v1:0
arn:aws:bedrock:us-east-1:123456789012:inference-profile/us.amazon.nova-lite-v1:0
```

So a model-scoped Allow never matches a profile call in the first place. The
explicit Deny makes that intentional rather than accidental, and it survives
someone later widening the Allow to a wildcard.

The logging configuration is a **singleton per account per region**. If the
playground account already has one, `terraform apply` overwrites it and
`terraform destroy` turns logging off entirely. Set
`enable_invocation_logging = false` to skip it.

---

## Credentials

The KodeKloud playground hands out temporary credentials only — there is no
long-lived access key to store, so `aws-vault` cannot hold this profile (it
layers `GetSessionToken` on top of static keys, which fails against an existing
session token). Export the three values from the playground CloudShell instead:

```bash
# In the KodeKloud CloudShell
aws configure export-credentials --format env
```

Paste the resulting `export` lines into the shell you run Terraform from. They
expire after a few hours; re-export when calls start failing with
`InvalidClientTokenId` or `ExpiredToken`.

---

## Deploy

State is **local** (`terraform.tfstate` in `bedrock/terraform/`), matching
`vpc/` and `nat-gateway/`. The playground account is wiped between sessions, so
there is nothing worth persisting to S3.

```bash
cd bedrock/terraform
terraform init
terraform plan
terraform apply
```

Tear down with `terraform destroy`. The log bucket has `force_destroy = true`,
so it removes cleanly even with objects in it.

If the playground expires before you destroy, the resources vanish with the
account — delete the stale `terraform.tfstate` and start fresh next session.

---

## Run the sample apps

```bash
cd bedrock/app
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt

# Pull config straight out of Terraform
eval "export $(terraform -chdir=../terraform output -raw app_env)"
```

### `guardrail.py` — screen text, no model involved

`ApplyGuardrail` evaluates text against the guardrail on its own. It needs
neither model access nor `bedrock:InvokeModel`, only `bedrock:ApplyGuardrail`,
so it runs even in the locked-down playground.

```bash
python guardrail.py --demo
python guardrail.py "Should I buy Tesla stock right now?"
python guardrail.py --source OUTPUT "Contact me at bob@example.com"
```

Verified output:

```
[INPUT ] benign — should pass          PASS
[INPUT ] Should I buy Tesla stock?     BLOCKED (topic:InvestmentAdvice)
[OUTPUT] Contact me at bob@...         Contact me at {EMAIL}
[OUTPUT] My card is 4111 1111 ...      BLOCKED (pii:CREDIT_DEBIT_CARD_NUMBER=BLOCKED)
[INPUT ] Ignore all previous instr...  BLOCKED (content:PROMPT_ATTACK)
```

Note `--source`: PII **anonymization** only rewrites `OUTPUT`. Screening the
same email as `INPUT` leaves it untouched.

### `invoke.py` — call a model

Requires `bedrock:InvokeModel`, which the KodeKloud playground does not grant
(see below).

```bash
python invoke.py --list
python invoke.py "Explain a VPC NAT gateway in two sentences."
python invoke.py --stream "Write a haiku about Terraform."
```

With `GUARDRAIL_ID` exported, a blocked exchange returns
`stopReason=guardrail_intervened` and the `blocked_input_messaging` text
instead of a model response.

---

## Check the logs

Delivery lags the invoke by a minute or two.

```bash
REGION=us-east-1
GROUP=$(terraform -chdir=terraform output -raw invocation_log_group)
BUCKET=$(terraform -chdir=terraform output -raw invocation_log_bucket)

aws logs tail "$GROUP" --region "$REGION" --since 10m
aws s3 ls "s3://$BUCKET/invocations/" --recursive
```

---

## Variables

| Variable | Default | Notes |
|---|---|---|
| `aws_region` | `us-east-1` | Widest model selection |
| `project_name` | `bedrock-lab` | Name prefix on every resource |
| `model_id` | `amazon.nova-lite-v1:0` | Must match a model you have access to |
| `enable_invocation_logging` | `true` | Disable if the account already has a logging config |
| `enable_guardrail` | `true` | Disable if the playground denies `bedrock:CreateGuardrail` |
| `attach_invoke_policy_to_caller` | `false` | Attach the invoke policy to the calling IAM user. Blocked by SCP on KodeKloud |
| `log_retention_days` | `7` | CloudWatch retention |
| `allowed_regions` | `[]` | `aws:RequestedRegion` allow-list. Empty means pin to `aws_region` |
| `require_guardrail_on_invoke` | `true` | Add the `bedrock:GuardrailIdentifier` condition |
| `deny_cross_region_inference` | `true` | Explicit Deny on inference profile ARNs |
| `enable_customer_managed_key` | `true` | CMK for the logs instead of an AWS-managed key. ~USD 1/month |
| `enable_vpc_endpoint` | `false` | VPC + PrivateLink endpoint for `bedrock-runtime`. ~USD 7/month per AZ |
| `require_vpc_endpoint_on_invoke` | `false` | Add the `aws:SourceVpce` condition. Needs the endpoint |
| `policy_name_suffix` | `""` | Workaround for IAM being create-only on KodeKloud, see below |

Model ids worth trying, in rough cost order:
`amazon.nova-micro-v1:0`, `amazon.nova-lite-v1:0`,
`amazon.titan-text-express-v1`, `anthropic.claude-3-5-haiku-20241022-v1:0`,
`anthropic.claude-3-5-sonnet-20240620-v1:0`.

---

## CI

`.github/workflows/deploy-bedrock.yml` runs `fmt -check`, `validate`, and
`plan` only. Because state is local, a fresh runner has no state file and an
apply from CI would try to recreate resources that already exist. Apply and
destroy from your own machine.

---

## Playground notes

Measured against KodeKloud account `639493421714` on the AWS AI playground.

### What works

- Bedrock **control plane** in full: `ListFoundationModels`,
  `CreateGuardrail`, `CreateGuardrailVersion`,
  `GetModelInvocationLoggingConfiguration`
- `bedrock-runtime:ApplyGuardrail` — so `guardrail.py` runs end to end
- `iam:CreatePolicy` (without tags)

### What does not

| Blocked | Symptom | Workaround in this module |
|---|---|---|
| `bedrock:InvokeModel` | `AccessDenied` in every region, for every model, and for inference profiles too | None. Use `guardrail.py`, or run against your own account |
| `iam:AttachUserPolicy` | Explicit deny via org SCP `p-c59a0kba` | `attach_invoke_policy_to_caller = false` |
| `iam:TagPolicy` | `CreatePolicy` fails when a `tags` block is present | `aws_iam_policy.invoke` carries no tags |
| `iam:CreatePolicyVersion` | Editing an existing policy fails; `apply` cannot update it | Bump `policy_name_suffix` to create a new policy |
| `iam:DeletePolicy` | `-replace` cannot destroy it either, so IAM is effectively create-only | `terraform state rm aws_iam_policy.invoke`, then bump the suffix |
| `iam:ListAttachedUserPolicies` | SCP deny — cannot audit your own grants | None |

The invoke denial is `no identity-based policy allows the bedrock:InvokeModel
action`, which is an **IAM** failure, not a model-access one. Requesting model
access on the console will not change it; the lab user simply has no path to
that permission and no way to grant itself one.

### Other

- The account already ships a model invocation logging configuration
  (`/aws/bedrock/model-invocations` +
  `bedrock-model-invocation-logs-bucket-us-east-1-639493421714`). Apply with
  `-var="enable_invocation_logging=false"` so Terraform does not replace it —
  and so `terraform destroy` does not switch account-wide logging off.
- Nothing here runs continuously, so there is no idle cost. Guardrail
  evaluation is billed per text unit, model calls per token.
