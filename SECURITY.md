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

### Signature Verification

Use the provided verification script:

```bash
export WEBHOOK_SECRET="your-shared-secret"
./scripts/verify-signature.sh payload.json "sha256=<received-hash>"
```

The script will:
- ✓ Exit 0 if signature is valid
- ✗ Exit 1 if signature is invalid or missing

## Azure DevOps Limitations

### Webhook Header Access

**Problem:** Azure DevOps webhook resources do not expose HTTP headers (including
`X-Hub-Signature-256`) to pipeline parameters or variables.

**Impact:** Signatures cannot be verified directly in the pipeline YAML before
the pipeline starts.

### Recommended Solutions

#### 1. Intermediate Webhook Proxy (Recommended)

Deploy a validation service that:
1. Receives webhook requests
2. Verifies HMAC signature
3. Forwards valid requests to Azure DevOps
4. Rejects invalid requests with 401/403

**Example architecture:**
```
GitHub Actions → API Gateway/Lambda → Verify Signature → Azure DevOps Webhook
```

**Benefits:**
- True signature verification before pipeline execution
- Additional request filtering and rate limiting
- Centralized audit logging

#### 2. Network Security Controls

Use Azure DevOps service connection settings or Azure networking to:
- Restrict webhook endpoint to specific IP ranges
- Use Azure Private Link for webhook endpoints
- Enable Azure DevOps audit logging

**Benefits:**
- Simpler to implement
- No additional infrastructure
- Complements signature verification

**Limitations:**
- IP allowlists can be bypassed if attacker compromises allowed network
- Does not verify request authenticity, only origin

#### 3. Signature Audit (Current Implementation)

The signature is sent with each request and can be:
- Logged in pipeline output for manual verification
- Extracted from pipeline logs for post-hoc auditing
- Used for forensic investigation if unauthorized triggers occur

**Benefits:**
- No additional infrastructure
- Provides audit trail

**Limitations:**
- Does not prevent unauthorized pipeline execution
- Requires manual review of logs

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
