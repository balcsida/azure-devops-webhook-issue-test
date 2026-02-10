# Quick Setup Guide

This guide walks you through securing your Azure DevOps webhook with HMAC signatures.

## Prerequisites

- Azure DevOps project with admin access
- GitHub repository with Actions enabled
- OpenSSL or similar tool for generating secrets

## Step 1: Generate Shared Secret

Generate a strong random secret for HMAC signing:

```bash
openssl rand -hex 32
```

**Save this value** - you'll need it for both GitHub and Azure DevOps.

## Step 2: Configure Azure DevOps

### Create Incoming Webhook Service Connection

1. Go to **Azure DevOps → Your Project → Project Settings**
2. Navigate to **Service connections** in the sidebar
3. Click **New service connection**
4. Select **Incoming Webhook** from the list
5. Fill in the details:
   - **Service connection name:** `DeploymentNotificationsWebHookConnection`
   - **Webhook name:** Choose a unique identifier (e.g., `qa-approval-webhook`)
   - **Description:** "Secured webhook for QA approval notifications"

### Configure Security

**Recommended: Use multiple security layers**

#### Layer 1: HTTP Header Validation (Recommended)

Configure the service connection to validate the HMAC signature header:

1. In the **HTTP Headers** section of the service connection:
   - **Header name:** `X-Hub-Signature-256`
   - **Header value:** `sha256=*`

   This validates that:
   - The header exists on every request
   - The value starts with `sha256=`
   - Rejects requests without the proper signature format

2. **What this provides:**
   - Ensures signature header is present
   - Validates header format
   - Defense-in-depth security layer
   - Audit trail in Azure DevOps logs

**Note:** Azure DevOps cannot cryptographically verify the HMAC signature value at the service connection level (since each request has a unique signature based on the payload). The header validation ensures the signature is present and properly formatted, while the cryptographic security comes from keeping both the webhook URL and the shared secret confidential.

#### Layer 2: HTTP Basic Auth (Optional, Additional Security)

Add basic authentication to the webhook URL:

1. In the service connection settings, note the webhook URL
2. Modify the URL to include credentials:
   ```
   https://username:password@dev.azure.com/{org}/_apis/...
   ```
3. Use strong credentials:
   - Username: Any identifier (e.g., `webhook-client`)
   - Password: Use the secret generated in Step 1

**Important:** If you add basic auth to the URL, you'll need to configure your webhook sender (GitHub Actions) to include these credentials.

#### Layer 3: Network Controls (Optional)

If your Azure DevOps plan supports it:

1. **IP Allowlisting:**
   - Get GitHub Actions IP ranges: `curl https://api.github.com/meta | jq .actions`
   - Configure allowed IPs in service connection settings

2. **Private Endpoints:**
   - Use Azure Private Link for webhook traffic
   - Configure Virtual Network Service Endpoints

### Save the Webhook URL

1. After creating the service connection, copy the **webhook URL**
2. Format: `https://dev.azure.com/{org}/_apis/public/distributedtask/webhooks/{name}?api-version=6.0-preview`
3. **Treat this URL as a secret** - it provides access to trigger your pipeline

## Step 3: Create Azure DevOps Pipeline

1. **Create a new pipeline:**
   - Go to **Pipelines → New pipeline**
   - Select your repository
   - Choose **Existing Azure Pipelines YAML file**
   - Path: `.azuredevops/webhook-triggered-pipeline.yml`

2. **Save the pipeline** (don't run it yet)

3. **Note the Pipeline ID:**
   - After saving, look at the URL
   - Format: `https://dev.azure.com/{org}/{project}/_build?definitionId=42`
   - The number after `definitionId=` is your pipeline ID

## Step 4: Configure GitHub Secrets

1. Go to your **GitHub repository → Settings → Secrets and variables → Actions**

2. Add the following **repository secrets:**

   | Secret Name | Value | Description |
   |------------|-------|-------------|
   | `ADO_WEBHOOK_URL` | Full webhook URL from Step 2 | The Azure DevOps webhook endpoint |
   | `ADO_WEBHOOK_SECRET` | Secret from Step 1 | Shared secret for HMAC signing |
   | `ADO_PAT` | Personal Access Token | Token with **Build → Read** permissions |
   | `ADO_ORG` | Your Azure DevOps org name | e.g., `mycompany` |
   | `ADO_PROJECT` | Your project name | e.g., `MyProject` |
   | `ADO_PIPELINE_ID` | Pipeline ID from Step 3 | e.g., `42` |

### How to Create a PAT:

1. Azure DevOps → User Settings → Personal Access Tokens
2. Click **New Token**
3. Name: `GitHub Actions Webhook Test`
4. Scopes: **Build → Read**
5. Copy the token immediately (it won't be shown again)

## Step 5: Test the Webhook

### Option A: GitHub Actions Workflow

1. Go to **GitHub → Actions → Test Azure DevOps Webhook Trigger**
2. Click **Run workflow**
3. Use default values or customize:
   - Request count: `3` (for quick test)
   - Delay: `5` seconds
   - Settle wait: `30` seconds
4. Click **Run workflow**

**Expected result:**
- Workflow should send 3 requests
- All 3 should trigger Azure DevOps pipeline runs
- Workflow should report "PASS"

### Option B: Manual Test with curl

```bash
# Set environment variables
export ADO_WEBHOOK_URL="<your-webhook-url>"
export ADO_WEBHOOK_SECRET="<your-secret>"

# Create test payload
payload='{"name":"qa-approval","sequence":1,"sent_at":"2024-01-01T00:00:00Z"}'

# Generate HMAC signature
signature=$(echo -n "$payload" | openssl dgst -sha256 -hmac "$ADO_WEBHOOK_SECRET" | sed 's/^.* //')

# Send webhook request
curl -X POST "$ADO_WEBHOOK_URL" \
  -H "Content-Type: application/json" \
  -H "X-Hub-Signature-256: sha256=$signature" \
  -d "$payload"
```

**Expected response:** `HTTP 200` and Azure DevOps pipeline should start

### Option C: Standalone Script

```bash
# Set environment variables
export ADO_WEBHOOK_URL="<your-webhook-url>"
export ADO_WEBHOOK_SECRET="<your-secret>"
export ADO_PAT="<your-pat>"
export ADO_ORG="<your-org>"
export ADO_PROJECT="<your-project>"
export ADO_PIPELINE_ID="<your-pipeline-id>"

# Run test script (sends 3 requests, waits 5s between, checks after 30s)
./scripts/test-webhook.sh 3 5 30
```

## Step 6: Verify Signature (Optional)

To manually verify a webhook signature:

```bash
# Save the payload to a file
echo '{"name":"qa-approval","sequence":1}' > payload.json

# Set your secret
export WEBHOOK_SECRET="<your-secret>"

# Verify the signature
./scripts/verify-signature.sh payload.json "sha256=<received-signature>"
```

## Troubleshooting

### Problem: Webhook returns 401 Unauthorized

**Solution:** Check HTTP Basic Auth credentials in the webhook URL

### Problem: Webhook returns 403 Forbidden

**Solutions:**
- Verify HMAC signature is correctly generated
- Check that webhook URL is correct and not expired
- Ensure service connection is properly configured

### Problem: Webhook returns 200 but pipeline doesn't start

**Solutions:**
- Check that pipeline filter matches payload (`name == qa-approval`)
- Verify pipeline is associated with the correct webhook connection
- Check Azure DevOps audit logs for webhook delivery
- This may be the intermittent bug this kit is designed to reproduce!

### Problem: Signature verification fails

**Solutions:**
- Ensure payload is exactly as sent (no whitespace changes)
- Verify secret is the same on both sides
- Check that signature uses lowercase hex encoding
- Ensure signature format is `sha256=<hex-hash>`

## Security Checklist

Before going to production:

- [ ] Generated strong random webhook secret (32+ bytes)
- [ ] Webhook secret stored in GitHub Secrets (not committed)
- [ ] Webhook URL kept confidential (treat as credential)
- [ ] HMAC signatures enabled on all webhook requests
- [ ] HTTP Basic Auth configured on webhook URL (recommended)
- [ ] IP allowlisting configured if available (optional)
- [ ] PAT has minimal required permissions (Build → Read)
- [ ] Tested webhook with valid signature (works)
- [ ] Tested webhook with invalid signature (rejected)
- [ ] Set up secret rotation schedule (every 90 days)
- [ ] Documented webhook URL and secret locations
- [ ] Configured monitoring/alerting for unauthorized triggers

## Next Steps

- Review [SECURITY.md](../SECURITY.md) for comprehensive security guidance
- Set up monitoring for webhook reliability
- Document incident response procedures
- Schedule regular secret rotation
- Review Azure DevOps audit logs periodically

## Support

For issues related to:
- **Azure DevOps webhook bug:** See [Developer Community issue #11016053](https://developercommunity.visualstudio.com/t/Intermittent-Webhook-Issue:-Pipeline-Not/11016053)
- **This test kit:** Open an issue in this repository
- **Azure DevOps security:** Contact Azure support
