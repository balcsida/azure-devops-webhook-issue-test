# Azure DevOps Service Connection Configuration

## Quick Reference: HTTP Header Setup

When creating your Incoming Webhook service connection in Azure DevOps, configure the HTTP header validation as follows:

### Service Connection Settings

**Basic Information:**
- **Service connection type:** Incoming Webhook
- **Service connection name:** `DeploymentNotificationsWebHookConnection`
- **Webhook name:** `qa-approval-webhook` (or your choice)
- **Description:** "Secured webhook with HMAC signature validation"

### HTTP Header Configuration

**Header Name:**
```
X-Hub-Signature-256
```

**Header Value:**
```
sha256=*
```

**Options:**
- ☑ **Required** (check this box)

### What This Does

✅ **Validates format:** Ensures the header value starts with `sha256=` followed by a hex hash

✅ **Rejects invalid requests:** Returns HTTP 403 for requests without the header

✅ **Defense-in-depth:** Adds an additional security layer beyond URL secrecy

❌ **Does NOT validate:** The cryptographic correctness of the HMAC (Azure DevOps service connections only support pattern matching, not cryptographic validation)

### Complete Configuration Screenshot Template

```
┌─────────────────────────────────────────────────────────────────┐
│ Create a service connection                                      │
├─────────────────────────────────────────────────────────────────┤
│                                                                   │
│ New Incoming Webhook service connection                          │
│                                                                   │
│ Service connection name *                                         │
│ ┌───────────────────────────────────────────────────────────┐   │
│ │ DeploymentNotificationsWebHookConnection                  │   │
│ └───────────────────────────────────────────────────────────┘   │
│                                                                   │
│ Webhook name *                                                    │
│ ┌───────────────────────────────────────────────────────────┐   │
│ │ qa-approval-webhook                                       │   │
│ └───────────────────────────────────────────────────────────┘   │
│                                                                   │
│ Description                                                       │
│ ┌───────────────────────────────────────────────────────────┐   │
│ │ Secured webhook with HMAC signature validation           │   │
│ └───────────────────────────────────────────────────────────┘   │
│                                                                   │
│ ▼ HTTP Headers (Click to expand)                                 │
│                                                                   │
│   Header name                                                     │
│   ┌─────────────────────────────────────────────────────────┐   │
│   │ X-Hub-Signature-256                                     │   │
│   └─────────────────────────────────────────────────────────┘   │
│                                                                   │
│   Header value                                                    │
│   ┌─────────────────────────────────────────────────────────┐   │
│   │ sha256=*                                                │   │
│   └─────────────────────────────────────────────────────────┘   │
│                                                                   │
│   ☑ Required                                                      │
│                                                                   │
│                                           [Save] [Save & Grant]   │
└─────────────────────────────────────────────────────────────────┘
```

## Step-by-Step Instructions

### Step 1: Navigate to Service Connections

1. Open your Azure DevOps project: `https://dev.azure.com/{your-org}/{your-project}`
2. Click **Project Settings** (bottom left)
3. Under **Pipelines**, click **Service connections**
4. Click **New service connection** (or **Create service connection**)

### Step 2: Select Connection Type

1. In the service connection type list, select **Incoming Webhook**
2. Click **Next**

### Step 3: Configure Basic Settings

1. **Service connection name:** Enter `DeploymentNotificationsWebHookConnection`
   - This must match the name in your pipeline YAML
2. **Webhook name:** Enter a unique identifier (e.g., `qa-approval-webhook`)
   - This becomes part of the webhook URL
3. **Description:** Enter descriptive text (optional)

### Step 4: Configure HTTP Headers

1. Expand the **HTTP Headers** section (click the ▼ arrow)
2. In **Header name**, enter: `X-Hub-Signature-256`
3. In **Header value**, enter: `sha256=*`
4. Check the **Required** checkbox
5. This ensures all incoming requests have the signature header

### Step 5: Configure Additional Security (Optional)

**Option 1: HTTP Authentication**
- Expand **HTTP Authentication**
- Enable authentication
- Set username and password
- Update your webhook sender to include these credentials

**Option 2: IP Restrictions**
- If available in your plan, add allowed IP ranges
- Get GitHub Actions IPs: `curl https://api.github.com/meta | jq .actions`

### Step 6: Save and Note the URL

1. Click **Save** (or **Save and grant access to all pipelines**)
2. After creation, click on the service connection to view details
3. Copy the **Webhook URL**
4. Format: `https://dev.azure.com/{org}/_apis/public/distributedtask/webhooks/{name}?api-version=6.0-preview`
5. **Keep this URL secret** - treat it as a credential

## Verification

After configuration, test that the header validation works:

### Test 1: Valid Request (Should Succeed)

```bash
# Generate valid signature
payload='{"name":"qa-approval","sequence":1}'
signature=$(echo -n "$payload" | openssl dgst -sha256 -hmac "your-secret" | sed 's/^.* //')

# Send request with valid header
curl -X POST "https://dev.azure.com/{org}/_apis/public/distributedtask/webhooks/{name}?api-version=6.0-preview" \
  -H "Content-Type: application/json" \
  -H "X-Hub-Signature-256: sha256=$signature" \
  -d "$payload"

# Expected: HTTP 200
```

### Test 2: Missing Header (Should Fail)

```bash
# Send request WITHOUT signature header
curl -X POST "https://dev.azure.com/{org}/_apis/public/distributedtask/webhooks/{name}?api-version=6.0-preview" \
  -H "Content-Type: application/json" \
  -d '{"name":"qa-approval","sequence":1}'

# Expected: HTTP 403 Forbidden
```

### Test 3: Invalid Header Format (Should Fail)

```bash
# Send request with wrong header format
curl -X POST "https://dev.azure.com/{org}/_apis/public/distributedtask/webhooks/{name}?api-version=6.0-preview" \
  -H "Content-Type: application/json" \
  -H "X-Hub-Signature-256: invalid-signature" \
  -d '{"name":"qa-approval","sequence":1}'

# Expected: HTTP 403 Forbidden
```

## Troubleshooting

### Issue: "HTTP Headers section not visible"

**Cause:** May not be available in all Azure DevOps plans or regions

**Solutions:**
1. Upgrade to a higher Azure DevOps plan
2. Use HTTP Basic Authentication instead
3. Use network-level IP restrictions
4. The HMAC signature is still sent and provides security through the shared secret

### Issue: "Header validation not working"

**Check:**
1. Header name is exactly: `X-Hub-Signature-256` (case-sensitive)
2. Header value is exactly: `sha256=*` (lowercase, with asterisk)
3. **Required** checkbox is checked
4. Service connection has been saved
5. Pipeline is using the correct service connection name

### Issue: "All requests rejected with 403"

**Check:**
1. Webhook sender is including the `X-Hub-Signature-256` header
2. Header value starts with `sha256=` (lowercase)
3. Followed by a hex hash (0-9, a-f)
4. Example valid format: `sha256=a1b2c3d4e5f6...`

## Next Steps

After configuring the service connection:

1. ✅ Add `ADO_WEBHOOK_URL` to GitHub Secrets (the webhook URL)
2. ✅ Add `ADO_WEBHOOK_SECRET` to GitHub Secrets (the shared HMAC secret)
3. ✅ Configure your pipeline to use this service connection
4. ✅ Test with the GitHub Actions workflow
5. ✅ Monitor Azure DevOps audit logs for rejected requests

## Security Notes

### What the Header Validation Provides

- **Format validation:** Ensures signature is present and formatted correctly
- **Defense-in-depth:** Additional layer beyond URL secrecy
- **Audit trail:** Rejected requests are logged
- **Fail-fast:** Invalid requests never reach the pipeline

### What the Header Validation Does NOT Provide

- **Cryptographic verification:** Azure DevOps cannot validate the HMAC signature value
- **Payload integrity:** Cannot detect if the payload was tampered with
- **Replay protection:** Same signature can be reused (add timestamps to payload)

### The Complete Security Model

Security comes from multiple layers:

1. **Webhook URL secrecy** - Only trusted parties have the URL
2. **HMAC shared secret** - Only trusted parties can generate valid signatures
3. **Header validation** - Ensures signature format is correct
4. **Payload filtering** - Pipeline only triggers for matching payloads (`name == qa-approval`)

## Related Documentation

- [Main Setup Guide](SETUP.md)
- [Security Guide](../SECURITY.md)
- [README](../README.md)
