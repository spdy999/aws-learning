#!/usr/bin/env python3
"""Invoke an Amazon Bedrock foundation model with the Converse API.

The Converse API is model-agnostic: the same request shape works for Nova,
Titan, Claude, Llama, and so on, so switching BEDROCK_MODEL_ID needs no code
change. Model-specific body formats are only required by the older
InvokeModel API.

Usage:
    export AWS_REGION=us-east-1
    export BEDROCK_MODEL_ID=amazon.nova-lite-v1:0
    # Optional, from `terraform output`:
    export GUARDRAIL_ID=... GUARDRAIL_VERSION=1

    python invoke.py "Explain a VPC NAT gateway in two sentences."
    python invoke.py --stream "Write a haiku about Terraform."
    python invoke.py --list           # show models this account can call
"""

import argparse
import os
import sys

import boto3
from botocore.exceptions import ClientError

DEFAULT_MODEL = "amazon.nova-lite-v1:0"
SYSTEM_PROMPT = "You are a concise assistant. Answer in at most three sentences."


def list_models(region: str) -> int:
    """Print the text models available in this region.

    Availability here does not mean the account is allowed to call them —
    model access is granted separately on the Bedrock console's
    'Model access' page and cannot be enabled through Terraform.
    """
    client = boto3.client("bedrock", region_name=region)
    summaries = client.list_foundation_models(byOutputModality="TEXT")["modelSummaries"]
    for model in sorted(summaries, key=lambda m: m["modelId"]):
        print(f"{model['modelId']:<60} {model.get('providerName', '')}")
    return 0


def build_guardrail_config() -> dict:
    """Return the guardrailConfig block, or an empty dict if unconfigured."""
    guardrail_id = os.environ.get("GUARDRAIL_ID")
    guardrail_version = os.environ.get("GUARDRAIL_VERSION")
    if not (guardrail_id and guardrail_version):
        return {}
    return {
        "guardrailConfig": {
            "guardrailIdentifier": guardrail_id,
            "guardrailVersion": guardrail_version,
            "trace": "enabled",
        }
    }


def converse(client, model_id: str, prompt: str) -> int:
    response = client.converse(
        modelId=model_id,
        system=[{"text": SYSTEM_PROMPT}],
        messages=[{"role": "user", "content": [{"text": prompt}]}],
        inferenceConfig={"maxTokens": 512, "temperature": 0.3},
        **build_guardrail_config(),
    )

    print(response["output"]["message"]["content"][0]["text"])

    usage = response["usage"]
    print(
        f"\n[stop_reason={response['stopReason']} "
        f"input_tokens={usage['inputTokens']} "
        f"output_tokens={usage['outputTokens']}]",
        file=sys.stderr,
    )

    if response["stopReason"] == "guardrail_intervened":
        print("[guardrail blocked this exchange]", file=sys.stderr)
    return 0


def converse_stream(client, model_id: str, prompt: str) -> int:
    response = client.converse_stream(
        modelId=model_id,
        system=[{"text": SYSTEM_PROMPT}],
        messages=[{"role": "user", "content": [{"text": prompt}]}],
        inferenceConfig={"maxTokens": 512, "temperature": 0.3},
        **build_guardrail_config(),
    )

    for event in response["stream"]:
        if "contentBlockDelta" in event:
            print(event["contentBlockDelta"]["delta"].get("text", ""), end="", flush=True)
        elif "metadata" in event:
            usage = event["metadata"]["usage"]
            print(
                f"\n\n[input_tokens={usage['inputTokens']} "
                f"output_tokens={usage['outputTokens']}]",
                file=sys.stderr,
            )
    print()
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Invoke a Bedrock model.")
    parser.add_argument("prompt", nargs="?", help="Prompt text to send")
    parser.add_argument("--stream", action="store_true", help="Stream the response")
    parser.add_argument("--list", action="store_true", help="List available text models")
    parser.add_argument(
        "--model",
        default=os.environ.get("BEDROCK_MODEL_ID", DEFAULT_MODEL),
        help="Model id (default: $BEDROCK_MODEL_ID)",
    )
    args = parser.parse_args()

    region = os.environ.get("AWS_REGION", "us-east-1")

    try:
        if args.list:
            return list_models(region)

        if not args.prompt:
            parser.error("a prompt is required unless --list is used")

        runtime = boto3.client("bedrock-runtime", region_name=region)
        if args.stream:
            return converse_stream(runtime, args.model, args.prompt)
        return converse(runtime, args.model, args.prompt)

    except ClientError as exc:
        code = exc.response["Error"]["Code"]
        print(f"{code}: {exc.response['Error']['Message']}", file=sys.stderr)
        if code == "AccessDeniedException":
            print(
                "Request model access for this model id on the Bedrock console "
                "('Model access'), and confirm the caller holds the invoke policy.",
                file=sys.stderr,
            )
        return 1


if __name__ == "__main__":
    sys.exit(main())
