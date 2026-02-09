#!/usr/bin/env bash
# test-webhook.sh — Standalone script to test Azure DevOps webhook reliability
#
# Sends identical webhook requests and checks whether pipeline runs were created.
# Useful for reproducing the intermittent trigger bug described at:
# https://developercommunity.visualstudio.com/t/Intermittent-Webhook-Issue:-Pipeline-Not/11016053
#
# Usage:
#   export ADO_WEBHOOK_URL="https://dev.azure.com/<org>/_apis/public/distributedtask/webhooks/<name>?api-version=6.0-preview"
#   export ADO_WEBHOOK_SECRET="<shared-secret-for-hmac>"
#   export ADO_PAT="<your-personal-access-token>"
#   export ADO_ORG="<org>"
#   export ADO_PROJECT="<project>"
#   export ADO_PIPELINE_ID="<pipeline-definition-id>"
#   ./scripts/test-webhook.sh [request_count] [delay_seconds] [settle_wait_seconds]

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
REQUEST_COUNT="${1:-10}"
DELAY_SECONDS="${2:-30}"
SETTLE_WAIT="${3:-120}"
PAYLOAD_NAME="qa-approval"

for var in ADO_WEBHOOK_URL ADO_WEBHOOK_SECRET ADO_PAT ADO_ORG ADO_PROJECT ADO_PIPELINE_ID; do
  if [ -z "${!var:-}" ]; then
    echo "ERROR: Required environment variable $var is not set." >&2
    exit 1
  fi
done

echo "============================================================"
echo " Azure DevOps Webhook Reliability Test"
echo "============================================================"
echo ""
echo " Webhook URL    : ${ADO_WEBHOOK_URL:0:60}..."
echo " Pipeline ID    : $ADO_PIPELINE_ID"
echo " Requests       : $REQUEST_COUNT"
echo " Delay between  : ${DELAY_SECONDS}s"
echo " Settle wait    : ${SETTLE_WAIT}s"
echo ""

# ---------------------------------------------------------------------------
# Phase 1 — Send webhook requests
# ---------------------------------------------------------------------------
declare -a TIMESTAMPS=()
sent=0

for i in $(seq 1 "$REQUEST_COUNT"); do
  ts=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  echo "[$ts] Sending request $i / $REQUEST_COUNT ..."

  payload=$(jq -n \
    --arg name "$PAYLOAD_NAME" \
    --arg seq "$i" \
    --arg ts "$ts" \
    '{ name: $name, sequence: ($seq | tonumber), sent_at: $ts }')

  # Generate HMAC-SHA256 signature
  signature=$(echo -n "$payload" | openssl dgst -sha256 -hmac "$ADO_WEBHOOK_SECRET" | sed 's/^.* //')

  http_code=$(curl -s -o /tmp/webhook_resp.txt -w '%{http_code}' \
    -X POST "$ADO_WEBHOOK_URL" \
    -H "Content-Type: application/json" \
    -H "X-Hub-Signature-256: sha256=$signature" \
    -d "$payload")

  body=$(cat /tmp/webhook_resp.txt)
  echo "  HTTP $http_code — $body"

  TIMESTAMPS+=("$ts")
  sent=$((sent + 1))

  if [ "$http_code" -eq 429 ]; then
    echo "  WARNING: Received HTTP 429 (rate limited)"
  elif [ "$http_code" -ne 200 ]; then
    echo "  WARNING: Unexpected HTTP status $http_code"
  fi

  if [ "$i" -lt "$REQUEST_COUNT" ]; then
    echo "  Waiting ${DELAY_SECONDS}s ..."
    sleep "$DELAY_SECONDS"
  fi
done

echo ""
echo "Sent $sent requests. Waiting ${SETTLE_WAIT}s for Azure DevOps to process..."
sleep "$SETTLE_WAIT"

# ---------------------------------------------------------------------------
# Phase 2 — Query pipeline runs via REST API
# ---------------------------------------------------------------------------
first_ts="${TIMESTAMPS[0]}"
api_url="https://dev.azure.com/${ADO_ORG}/${ADO_PROJECT}/_apis/build/builds?definitions=${ADO_PIPELINE_ID}&\$top=50&reasonFilter=trigger&api-version=7.1"

echo ""
echo "Querying pipeline runs since $first_ts ..."

runs_json=$(curl -s -u ":${ADO_PAT}" "$api_url")

total_runs=$(echo "$runs_json" | jq '.count')
echo "API returned $total_runs recent run(s)."
echo ""

echo "--- Pipeline Runs ---"
echo "$runs_json" | jq -r \
  '.value[] | "  Run \(.id) | \(.status) | \(.result // "in_progress") | Queued: \(.queueTime) | Reason: \(.reason)"'
echo ""

runs_in_window=$(echo "$runs_json" | jq --arg since "$first_ts" \
  '[.value[] | select(.queueTime >= $since)] | length')

echo "Runs created since first webhook: $runs_in_window"
echo ""

# ---------------------------------------------------------------------------
# Phase 3 — Verdict
# ---------------------------------------------------------------------------
echo "============================================================"
if [ "$runs_in_window" -eq "$sent" ]; then
  echo " PASS: All $sent webhook requests triggered a pipeline run."
  echo "============================================================"
  exit 0
elif [ "$runs_in_window" -eq 0 ]; then
  echo " FAIL: None of the $sent requests triggered a pipeline run!"
  echo "       Bug reproduced — webhook returned HTTP 200 but no run started."
  echo "============================================================"
  exit 1
else
  missed=$((sent - runs_in_window))
  echo " PARTIAL FAIL: $runs_in_window / $sent requests triggered a run."
  echo "               $missed request(s) silently dropped (HTTP 200, no run)."
  echo "               Bug reproduced — intermittent webhook trigger failure."
  echo "============================================================"
  exit 1
fi
