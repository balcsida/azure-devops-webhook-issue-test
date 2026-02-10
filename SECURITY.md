# Security Guide

This document describes the security features and best practices for the Azure
DevOps webhook test kit.

## HMAC Signature Verification

### Overview

All webhook requests are signed with **HMAC-SHA256** to ensure authenticity and
prevent unauthorized pipeline triggers.

- **Algorithm:** HMAC-SHA256
- **Header:** `X-Hub-Signature-256: sha256=<hex-hash>`
- **Format:** Follows GitHub webhook signature convention

### Setup

1. **Generate a strong shared secret:**
   ```bash
   openssl rand -hex 32
   ```

2. **Store the secret securely:**
   - GitHub: Add as repository secret `ADO_WEBHOOK_SECRET`
   - Azure DevOps: Add as pipeline variable `WEBHOOK_SECRET` (mark as secret)
   - Local/CI: Export as environment variable

3. **Never commit secrets to version control**

### Signature Generation

The sender computes the signature as follows:

```bash
payload='{"name":"qa-approval","sequence":1}'
signature=$(echo -n "$payload" | openssl dgst -sha256 -hmac "$SECRET" | sed 's/^.* //')
echo "X-Hub-Signature-256: sha256=$signature"
```

### Azure DevOps Service Connection Configuration

**Step-by-step setup:**

1. **Navigate to Service Connections:**
   ```
   Azure DevOps → Project Settings → Service connections → New service connection
   ```

2. **Create Incoming Webhook:**
   - Connection type: **Incoming Webhook**
   - Service connection name: `DeploymentNotificationsWebHookConnection`
   - Webhook name: Choose a unique identifier
   - Description: "Webhook for deployment notifications"

3. **Configure Authentication:**

   **Primary: HTTP Header Validation (Recommended)**

   In the service connection configuration:

   - **Section:** HTTP Headers
   - **Header name:** `X-Hub-Signature-256`
   - **Header value:** `sha256=*`

   **What this does:**
   - ✅ Requires the `X-Hub-Signature-256` header on all requests
   - ✅ Validates format: must start with `sha256=` followed by hex characters
   - ✅ Rejects requests missing the header (returns 403 Forbidden)
   - ✅ Rejects requests with malformed signatures

   **Screenshot/Example:**
   ```
   HTTP Headers Configuration
   ┌─────────────────────────────────────────┐
   │ Header name:  X-Hub-Signature-256       │
   │ Header value: sha256=*                  │
   │ ☑ Required                              │
   └─────────────────────────────────────────┘
   ```

   **Additional: HTTP Basic Authentication (Optional)**
   - Enable: ✓ HTTP Authentication
   - Username: `webhook-client`
   - Password: Generate with `openssl rand -hex 32`
   - Update webhook sender to include: `Authorization: Basic <base64>`

   **Option C: Service Hooks Secret (alternative)**
   - Some Azure DevOps plans support webhook secrets
   - Configure shared secret at service connection level
   - Azure DevOps validates signature automatically

4. **Network Security (recommended):**
   - Restrict IP addresses: Add GitHub Actions IP ranges
   - Get current ranges: `curl https://api.github.com/meta | jq .actions`

5. **Save and Note URL:**
   - Copy the webhook URL provided
   - Format: `https://dev.azure.com/{org}/_apis/public/distributedtask/webhooks/{name}?api-version=6.0-preview`
   - **Keep this URL confidential** - treat it as a credential

6. **Test Configuration:**
   ```bash
   # Send test request with signature
   export ADO_WEBHOOK_URL="<your-webhook-url>"
   export ADO_WEBHOOK_SECRET="<your-secret>"

   payload='{"name":"qa-approval","sequence":1}'
   sig=$(echo -n "$payload" | openssl dgst -sha256 -hmac "$ADO_WEBHOOK_SECRET" | sed 's/^.* //')

   curl -X POST "$ADO_WEBHOOK_URL" \
     -H "Content-Type: application/json" \
     -H "X-Hub-Signature-256: sha256=$sig" \
     -d "$payload"
   ```

### Signature Verification

Use the provided verification script:

```bash
export WEBHOOK_SECRET="your-shared-secret"
./scripts/verify-signature.sh payload.json "sha256=<received-hash>"
```

The script will:
- ✓ Exit 0 if signature is valid
- ✗ Exit 1 if signature is invalid or missing

## Azure DevOps Service Connection Security

### Primary Security Approach: Service Connection Configuration

Azure DevOps Incoming Webhook service connections provide built-in security features:

#### 1. HTTP Header Validation (Recommended)

**Setup:**
1. Go to **Project Settings → Service Connections**
2. Select your webhook service connection
3. Configure **HTTP Headers**:
   - **Header name:** `X-Hub-Signature-256`
   - **Header value:** `sha256=*`

   This pattern validation:
   - ✅ Ensures the header is present on every request
   - ✅ Validates the value starts with `sha256=`
   - ✅ Accepts any hex hash after the prefix
   - ❌ Rejects requests without proper signature format

**What this validates:**
- Header presence (required)
- Header format (matches pattern)
- Defense-in-depth security layer

**What this does NOT validate:**
- The cryptographic correctness of the HMAC signature
- The actual signature value (Azure DevOps service connections only support static value or pattern matching, not dynamic cryptographic validation)

**Security Model:**
The cryptographic security comes from:
1. **Webhook URL secrecy** - Only trusted parties have the URL
2. **HMAC shared secret** - Only trusted parties can generate valid signatures
3. **Header validation** - Ensures signature is present and properly formatted

**Benefits:**
- No additional infrastructure required
- Validation happens before pipeline triggers
- Native Azure DevOps feature
- Audit trail of rejected requests

**Availability:** Header validation features depend on your Azure DevOps plan and organization settings.

#### 2. HTTP Basic Authentication

Add credentials directly to the webhook URL:

```
https://username:password@dev.azure.com/{org}/_apis/public/distributedtask/webhooks/{name}
```

**Setup:**
1. Generate strong username and password
2. Configure webhook sender to include credentials
3. Azure DevOps validates before triggering pipeline

**Benefits:**
- Simple to implement
- Supported on all Azure DevOps plans
- Works with HMAC signatures for defense-in-depth

#### 3. Network Security Controls

Use Azure networking features:
- **IP Allowlisting:** Configure allowed IP ranges in service connection
- **Azure Private Link:** Restrict webhook to private network
- **Azure Firewall:** Filter webhook traffic at network layer

**Benefits:**
- Network-level protection
- Complements application-level authentication
- Integrates with existing Azure security

### Advanced: Webhook Validation Proxy (Optional)

For organizations requiring additional validation logic, deploy an intermediate proxy. See `examples/webhook-proxy/` for implementation.

**Use cases:**
- Custom validation rules beyond HMAC
- Rate limiting per sender
- Request transformation/enrichment
- Multi-tenant webhook routing
- Compliance logging requirements

**When NOT needed:**
- Standard HMAC signature validation (use service connection)
- Simple IP-based access control (use Azure networking)
- Basic authentication (use service connection)

## Secret Management Best Practices

### Secret Rotation

Rotate the webhook secret periodically:

1. Generate new secret: `openssl rand -hex 32`
2. Update GitHub repository secret
3. Update Azure DevOps pipeline variable
4. Test with new secret
5. Revoke old secret

Recommended rotation frequency: **Every 90 days** or immediately if compromised.

### Secret Storage

| Environment | Storage Method |
|-------------|----------------|
| GitHub Actions | Repository/Organization Secrets |
| Azure DevOps | Pipeline Variables (secret) or Variable Groups |
| Local Development | Environment variables (never commit) |
| Production | Azure Key Vault or equivalent secrets management |

### Secret Compromise Response

If the webhook secret is compromised:

1. **Immediately rotate the secret** following steps above
2. **Review Azure DevOps pipeline run logs** for unauthorized executions
3. **Review Azure DevOps audit logs** for suspicious activity
4. **Rotate the webhook URL** by recreating the service connection
5. **Document the incident** for security review

## Additional Security Controls

### Payload Validation

The webhook filter validates the `name` field:

```yaml
filters:
  - path: name
    value: qa-approval
```

**Add additional filters** for defense in depth:
- Timestamp validation (reject old requests)
- Sequence number validation (detect replay attacks)
- Source identifier validation

### Rate Limiting

Monitor for unusual webhook patterns:
- Rapid succession of requests
- Requests outside business hours
- Requests from unexpected sources (if using proxy)

### Monitoring and Alerting

Set up alerts for:
- Failed signature verifications (if using proxy)
- Unexpected pipeline triggers
- Webhook endpoint access from unauthorized IPs
- Changes to webhook service connection configuration

## Testing Signature Verification

### Test Valid Signature

```bash
export WEBHOOK_SECRET="test-secret-123"
echo '{"name":"qa-approval","sequence":1}' > test-payload.json

# Generate signature
sig=$(openssl dgst -sha256 -hmac "$WEBHOOK_SECRET" < test-payload.json | sed 's/^.* //')

# Verify (should succeed)
./scripts/verify-signature.sh test-payload.json "sha256=$sig"
```

### Test Invalid Signature

```bash
# Verify with wrong signature (should fail)
./scripts/verify-signature.sh test-payload.json "sha256=invalid123"
```

### Test Modified Payload

```bash
# Generate signature for original payload
sig=$(openssl dgst -sha256 -hmac "$WEBHOOK_SECRET" < test-payload.json | sed 's/^.* //')

# Modify payload
echo '{"name":"MODIFIED","sequence":1}' > test-payload.json

# Verify with original signature (should fail)
./scripts/verify-signature.sh test-payload.json "sha256=$sig"
```

## Security Checklist

- [ ] Generated strong random webhook secret (32+ bytes)
- [ ] Stored secret securely (GitHub Secrets / Azure Key Vault)
- [ ] Never committed secrets to version control
- [ ] Configured HMAC signature generation in webhook senders
- [ ] Tested signature verification with `verify-signature.sh`
- [ ] Implemented webhook validation proxy (recommended) or network controls
- [ ] Set up monitoring and alerting for unauthorized triggers
- [ ] Documented secret rotation procedure
- [ ] Scheduled regular secret rotation (90 days)
- [ ] Reviewed Azure DevOps audit logs regularly

## References

- [GitHub Webhook Security](https://docs.github.com/en/webhooks/using-webhooks/validating-webhook-deliveries)
- [Azure DevOps Service Connections](https://learn.microsoft.com/en-us/azure/devops/pipelines/library/service-endpoints)
- [OWASP Webhook Security Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Webhook_Security_Cheat_Sheet.html)
