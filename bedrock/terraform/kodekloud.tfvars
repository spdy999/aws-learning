# KodeKloud AI playground.
#
# Usage:
#   terraform apply -var-file=kodekloud.tfvars
#
# Everything the playground forbids is switched off here. Each setting exists
# because an apply failed against it, not out of caution.

# The account already has a model invocation logging configuration. Applying
# ours would replace it, and destroying ours would turn account-wide logging
# off rather than just removing our own.
enable_invocation_logging = false

# iam:TagPolicy is denied. CreatePolicy fails outright when a tags block is
# present.
tag_iam_policy = false

# iam:AttachUserPolicy is denied by organization SCP p-c59a0kba, so the lab
# user cannot grant itself anything. This is why bedrock:InvokeModel stays
# unreachable here no matter what the policy says.
attach_invoke_policy_to_caller = false

# iam:CreatePolicyVersion and iam:DeletePolicy are both denied, making IAM
# policies create-only: they can be neither updated nor replaced. Bump this
# suffix to land a new policy, after `terraform state rm module.invoke_policy.aws_iam_policy.this`.
policy_name_suffix = "-v2"

# Costs roughly USD 7 per month per AZ, and the playground is short-lived.
enable_vpc_endpoint = false
