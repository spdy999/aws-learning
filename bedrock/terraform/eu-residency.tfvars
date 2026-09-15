# EU data residency profile — the shape the Koerber JD describes.
#
# Usage:
#   terraform apply -var-file=eu-residency.tfvars
#
# Run this against an account where you actually hold bedrock:InvokeModel;
# the KodeKloud playground denies it.

aws_region = "eu-central-1"

# Anthropic Claude is available in eu-central-1. Confirm access is granted on
# the Bedrock console first — that step has no API and no Terraform resource.
model_id = "anthropic.claude-3-5-sonnet-20240620-v1:0"

# The residency control. The credential cannot call Bedrock outside this list
# regardless of how the SDK is configured.
allowed_regions = ["eu-central-1"]

# Refuses inference profile ARNs outright. Cross-region profiles route to other
# regions for capacity and would silently move prompt data out of the EU.
deny_cross_region_inference = true

# Every model call must carry the guardrail, enforced through the
# bedrock:GuardrailIdentifier condition key.
require_guardrail_on_invoke = true

# Private path only: PrivateLink endpoint, plus an aws:SourceVpce condition so
# a leaked credential is useless from the open internet.
enable_vpc_endpoint            = true
require_vpc_endpoint_on_invoke = true

# Prompts and responses land in the logs in full, so they get their own key.
enable_invocation_logging   = true
enable_customer_managed_key = true
log_retention_days          = 30

attach_invoke_policy_to_caller = true
tag_iam_policy                 = true
