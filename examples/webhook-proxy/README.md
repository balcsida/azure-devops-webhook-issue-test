# Webhook Validation Proxy Example

This directory contains an example implementation of a webhook validation proxy
that verifies HMAC signatures before forwarding requests to Azure DevOps.

## Architecture

```
Webhook Sender → Proxy (verify signature) → Azure DevOps Webhook Endpoint
                    ↓
              [403 if invalid]
```

## Implementations

### Node.js / Express

See `server.js` for a simple Express server that:
1. Receives webhook POST requests
2. Verifies `X-Hub-Signature-256` header
3. Forwards valid requests to Azure DevOps
4. Rejects invalid requests with 403 Forbidden

**Deploy to:**
- Azure Functions
- AWS Lambda + API Gateway
- Google Cloud Functions
- Any Node.js hosting platform

### Usage

```bash
# Install dependencies
npm install express

# Set environment variables
export WEBHOOK_SECRET="your-shared-secret"
export ADO_WEBHOOK_URL="https://dev.azure.com/..."

# Start proxy
node server.js

# Proxy listens on http://localhost:3000/webhook
# Update your webhook sender to use this URL instead
```

### Testing

```bash
# Generate test signature
payload='{"name":"qa-approval","sequence":1}'
sig=$(echo -n "$payload" | openssl dgst -sha256 -hmac "$WEBHOOK_SECRET" | sed 's/^.* //')

# Send valid request (should forward to Azure DevOps)
curl -X POST http://localhost:3000/webhook \
  -H "Content-Type: application/json" \
  -H "X-Hub-Signature-256: sha256=$sig" \
  -d "$payload"

# Send invalid request (should return 403)
curl -X POST http://localhost:3000/webhook \
  -H "Content-Type: application/json" \
  -H "X-Hub-Signature-256: sha256=invalid" \
  -d "$payload"
```

## Production Deployment

### Azure Functions

```bash
# Install Azure Functions Core Tools
npm install -g azure-functions-core-tools@4

# Create function app
func init webhook-proxy --worker-runtime node
cd webhook-proxy
func new --template "HTTP trigger" --name validateWebhook

# Copy server.js logic to index.js
# Deploy
func azure functionapp publish <your-function-app-name>
```

### AWS Lambda

```bash
# Package the function
zip -r function.zip server.js package.json node_modules/

# Create Lambda function
aws lambda create-function \
  --function-name webhook-validator \
  --runtime nodejs20.x \
  --handler server.handler \
  --zip-file fileb://function.zip \
  --environment "Variables={WEBHOOK_SECRET=xxx,ADO_WEBHOOK_URL=xxx}"

# Create API Gateway to trigger Lambda
```

## Security Considerations

1. **HTTPS Only:** Always use HTTPS in production
2. **Secret Management:** Use Azure Key Vault / AWS Secrets Manager
3. **Rate Limiting:** Implement rate limiting to prevent abuse
4. **Logging:** Log all verification attempts for audit
5. **Timeout:** Set reasonable timeout for Azure DevOps forwarding
6. **Error Handling:** Don't leak Azure DevOps URL in error messages

## Monitoring

Add monitoring for:
- Number of webhook requests received
- Signature verification success/failure rate
- Azure DevOps forwarding latency
- Error rates

## Alternative: Azure API Management

For enterprise deployments, consider Azure API Management with:
- Built-in signature validation policies
- Rate limiting and throttling
- Centralized logging and analytics
- Integration with Azure DevOps

Example policy:

```xml
<policies>
  <inbound>
    <validate-jwt header-name="X-Hub-Signature-256" />
    <rate-limit calls="100" renewal-period="60" />
  </inbound>
  <backend>
    <forward-request />
  </backend>
</policies>
```
