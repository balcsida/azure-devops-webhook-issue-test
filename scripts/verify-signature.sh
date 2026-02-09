#!/usr/bin/env bash
# verify-signature.sh — Verify HMAC-SHA256 webhook signature
#
# This script demonstrates how to verify the webhook signature.
# Use this for implementing an intermediate webhook proxy/validator.
#
# Usage:
#   export WEBHOOK_SECRET="your-shared-secret"
#   ./scripts/verify-signature.sh <payload-file> <signature>
#
# Example:
#   echo '{"name":"qa-approval","sequence":1}' > payload.json
#   ./scripts/verify-signature.sh payload.json "sha256=abc123..."

set -euo pipefail

if [ $# -lt 2 ]; then
  echo "Usage: $0 <payload-file> <signature>" >&2
  echo "" >&2
  echo "Example:" >&2
  echo "  export WEBHOOK_SECRET='your-secret'" >&2
  echo "  $0 payload.json 'sha256=abc123...'" >&2
  exit 1
fi

if [ -z "${WEBHOOK_SECRET:-}" ]; then
  echo "ERROR: WEBHOOK_SECRET environment variable is not set" >&2
  exit 1
fi

PAYLOAD_FILE="$1"
RECEIVED_SIGNATURE="$2"

if [ ! -f "$PAYLOAD_FILE" ]; then
  echo "ERROR: Payload file '$PAYLOAD_FILE' not found" >&2
  exit 1
fi

# Extract the hash from "sha256=<hash>" format
if [[ "$RECEIVED_SIGNATURE" =~ ^sha256=([a-f0-9]+)$ ]]; then
  received_hash="${BASH_REMATCH[1]}"
else
  echo "ERROR: Invalid signature format. Expected 'sha256=<hash>'" >&2
  exit 1
fi

# Calculate expected signature
expected_hash=$(openssl dgst -sha256 -hmac "$WEBHOOK_SECRET" < "$PAYLOAD_FILE" | sed 's/^.* //')

echo "Received hash : $received_hash"
echo "Expected hash : $expected_hash"
echo ""

# Compare signatures (constant-time comparison not needed for this demo)
if [ "$received_hash" = "$expected_hash" ]; then
  echo "✓ Signature verified successfully"
  exit 0
else
  echo "✗ Signature verification FAILED"
  echo "  The webhook request may be forged or the secret is incorrect"
  exit 1
fi
