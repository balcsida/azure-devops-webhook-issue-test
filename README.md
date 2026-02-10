# Azure DevOps Webhook Intermittent Trigger Bug — Test Kit

Reproduction and test tooling for the intermittent Azure DevOps webhook trigger
bug reported at
[Developer Community #11016053](https://developercommunity.visualstudio.com/t/Intermittent-Webhook-Issue:-Pipeline-Not/11016053).

## Bug Summary

A pipeline with a `webhooks` resource sometimes fails to start even though the
webhook endpoint responds with **HTTP 200**.  Resending the exact same request
later triggers the pipeline successfully.  No HTTP 429 or error response is ever
returned — the request is silently dropped.

> **🔒 Security:** All webhook requests are secured with HMAC-SHA256 signatures.
> See [SECURITY.md](SECURITY.md) for setup and best practices.

## Repository Contents

| Path | Description |
|---|---|
| `.azuredevops/webhook-triggered-pipeline.yml` | Azure DevOps pipeline YAML with a webhook resource and filter (`name == qa-approval`). Import this into Azure Pipelines. |
| `.github/workflows/test-webhook-trigger.yml` | GitHub Actions workflow (manual `workflow_dispatch`) that sends N webhook requests and verifies whether each one produced a pipeline run. |
| `scripts/test-webhook.sh` | Standalone Bash script for the same test — usable from any CI or local machine. |
| `scripts/verify-signature.sh` | HMAC-SHA256 signature verification utility for validating webhook authenticity. |
| `docs/SETUP.md` | **⭐ Step-by-step setup guide** for configuring Azure DevOps webhooks with HMAC security. |
| `SECURITY.md` | Comprehensive security guide covering HMAC signatures, secret management, and best practices. |
| `examples/webhook-proxy/` | Optional: Advanced webhook validation proxy for custom validation logic. |

## Setup

> **📖 Quick Start:** See [docs/SETUP.md](docs/SETUP.md) for a detailed step-by-step setup guide with security configuration.

### 1. Azure DevOps Side

1. **Create an Incoming Webhook service connection** in your Azure DevOps project:
   - Go to **Project Settings → Service connections → New service connection**
   - Select **Incoming Webhook**
   - Name: `DeploymentNotificationsWebHookConnection`
   - **Webhook Name**: Choose a unique name (this appears in the webhook URL)
   - **Secret**: Leave empty (signature validation is done via headers)
   - **HTTP Headers** (RECOMMENDED):
     - Header name: `X-Hub-Signature-256`
     - Header value: `sha256=*`
     - Mark as Required
     - This validates all requests have a properly formatted HMAC signature
   - Click **Save**

2. **Create a new pipeline** pointing at
   `.azuredevops/webhook-triggered-pipeline.yml` in this repository (or copy
   the YAML into your own repo).

3. Note down:
   - The **Webhook URL** (from the service connection, format: `https://dev.azure.com/{org}/_apis/public/distributedtask/webhooks/{name}?api-version=6.0-preview`)
   - The **Pipeline definition ID** (visible in the URL when viewing the
     pipeline, e.g. `definitionId=42`)

> **🔒 Security:** The webhook URL itself provides some security through obscurity, but HMAC signatures add cryptographic authentication. Keep both the URL and secret confidential.

### 2. GitHub Actions Side

Add the following **repository secrets**:

| Secret | Value |
|---|---|
| `ADO_WEBHOOK_URL` | Full incoming webhook URL |
| `ADO_WEBHOOK_SECRET` | Shared secret for HMAC-SHA256 signature (generate a strong random string) |
| `ADO_PAT` | Azure DevOps PAT with **Build → Read** scope |
| `ADO_ORG` | Azure DevOps organisation name |
| `ADO_PROJECT` | Azure DevOps project name |
| `ADO_PIPELINE_ID` | Pipeline definition ID |

**Generate a webhook secret:**
```bash
# Generate a secure random secret (32 bytes)
openssl rand -hex 32
```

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
export ADO_WEBHOOK_SECRET="your-shared-secret"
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

## Security — HMAC Signature Verification

All webhook requests are now signed with **HMAC-SHA256** to prevent unauthorized
triggers. Each request includes an `X-Hub-Signature-256` header containing the
signature.

### How It Works

1. **Sender** generates HMAC-SHA256 signature of the JSON payload using the
   shared secret.
2. **Sender** includes signature in `X-Hub-Signature-256: sha256=<hash>` header.
3. **Receiver** should verify the signature before processing the webhook.

### Verifying Signatures

Use the included verification script:

```bash
export WEBHOOK_SECRET="your-shared-secret"
./scripts/verify-signature.sh payload.json "sha256=abc123..."
```

### Azure DevOps Configuration

✅ **Service Connection Security:** Configure authentication at the service connection level:

1. **HMAC Signature Validation:**
   - The webhook sender includes `X-Hub-Signature-256` header
   - Azure DevOps service connections can validate required headers
   - Configure this in Service Connection settings (if supported by your plan)

2. **Additional Security Options:**
   - **HTTP Basic Auth:** Add username/password to the webhook URL
   - **IP Allowlisting:** Restrict service connection to known IP ranges
   - **Azure Virtual Network:** Use private endpoints for webhook traffic

3. **Defense in Depth:**
   - HMAC signature + service connection URL secrecy
   - Network-level controls via Azure NSG/Firewall
   - Audit logging via Azure DevOps audit stream

> **Note:** Header validation availability depends on your Azure DevOps plan and region.

### Signature Format

The signature header follows GitHub's convention:
```
X-Hub-Signature-256: sha256=<hex-encoded-hmac>
```

## Workarounds Mentioned in the Community Thread

- **Retry** — Resend the exact same webhook payload; subsequent attempts often
  succeed.
- **Default branch toggle** — Switch the pipeline's default branch away from
  `master` and back.  This clears a suspected YAML cache but does not
  consistently fix the issue.
