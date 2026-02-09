# Azure DevOps Webhook Intermittent Trigger Bug — Test Kit

Reproduction and test tooling for the intermittent Azure DevOps webhook trigger
bug reported at
[Developer Community #11016053](https://developercommunity.visualstudio.com/t/Intermittent-Webhook-Issue:-Pipeline-Not/11016053).

## Bug Summary

A pipeline with a `webhooks` resource sometimes fails to start even though the
webhook endpoint responds with **HTTP 200**.  Resending the exact same request
later triggers the pipeline successfully.  No HTTP 429 or error response is ever
returned — the request is silently dropped.

## Repository Contents

| Path | Description |
|---|---|
| `.azuredevops/webhook-triggered-pipeline.yml` | Azure DevOps pipeline YAML with a webhook resource and filter (`name == qa-approval`). Import this into Azure Pipelines. |
| `.github/workflows/test-webhook-trigger.yml` | GitHub Actions workflow (manual `workflow_dispatch`) that sends N webhook requests and verifies whether each one produced a pipeline run. |
| `scripts/test-webhook.sh` | Standalone Bash script for the same test — usable from any CI or local machine. |

## Setup

### 1. Azure DevOps Side

1. **Create an Incoming Webhook service connection** in your Azure DevOps
   project named `DeploymentNotificationsWebHookConnection`.
2. **Create a new pipeline** pointing at
   `.azuredevops/webhook-triggered-pipeline.yml` in this repository (or copy
   the YAML into your own repo).
3. Note down:
   - The **Webhook URL** (from the service connection).
   - The **Pipeline definition ID** (visible in the URL when viewing the
     pipeline, e.g. `definitionId=42`).

### 2. GitHub Actions Side

Add the following **repository secrets**:

| Secret | Value |
|---|---|
| `ADO_WEBHOOK_URL` | Full incoming webhook URL |
| `ADO_PAT` | Azure DevOps PAT with **Build → Read** scope |
| `ADO_ORG` | Azure DevOps organisation name |
| `ADO_PROJECT` | Azure DevOps project name |
| `ADO_PIPELINE_ID` | Pipeline definition ID |

### 3. Running the Test

#### Via GitHub Actions

1. Go to **Actions → Test Azure DevOps Webhook Trigger**.
2. Click **Run workflow**.
3. Configure:
   - `request_count` — number of identical webhook requests (default: 10)
   - `delay_seconds` — pause between requests (default: 30)
   - `settle_wait_seconds` — wait time before checking runs (default: 120)
4. The workflow will **fail** if any request was silently dropped, confirming
   the bug.

#### Via the standalone script

```bash
export ADO_WEBHOOK_URL="https://dev.azure.com/..."
export ADO_PAT="your-pat"
export ADO_ORG="your-org"
export ADO_PROJECT="your-project"
export ADO_PIPELINE_ID="42"

./scripts/test-webhook.sh 10 30 120
#                         ^   ^   ^
#                         |   |   └── settle wait (seconds)
#                         |   └────── delay between requests (seconds)
#                         └────────── number of requests
```

## Expected Results

- **PASS** — Every webhook request produced exactly one pipeline run.
- **PARTIAL FAIL** — Some requests were silently dropped (HTTP 200 but no run).
  This reproduces the bug.
- **FAIL** — None of the requests triggered a run.

## Workarounds Mentioned in the Community Thread

- **Retry** — Resend the exact same webhook payload; subsequent attempts often
  succeed.
- **Default branch toggle** — Switch the pipeline's default branch away from
  `master` and back.  This clears a suspected YAML cache but does not
  consistently fix the issue.
