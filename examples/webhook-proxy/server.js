#!/usr/bin/env node
/**
 * Webhook Validation Proxy
 *
 * Verifies HMAC-SHA256 signatures on incoming webhook requests before
 * forwarding them to Azure DevOps. Rejects requests with invalid signatures.
 *
 * Environment variables:
 *   WEBHOOK_SECRET    - Shared secret for HMAC verification (required)
 *   ADO_WEBHOOK_URL   - Azure DevOps webhook endpoint URL (required)
 *   PORT              - Port to listen on (default: 3000)
 *   LOG_LEVEL         - Logging level: debug, info, warn, error (default: info)
 */

const http = require('http');
const https = require('https');
const crypto = require('crypto');
const { URL } = require('url');

// Configuration
const config = {
  secret: process.env.WEBHOOK_SECRET,
  adoWebhookUrl: process.env.ADO_WEBHOOK_URL,
  port: process.env.PORT || 3000,
  logLevel: process.env.LOG_LEVEL || 'info',
};

// Validate configuration
if (!config.secret) {
  console.error('ERROR: WEBHOOK_SECRET environment variable is required');
  process.exit(1);
}
if (!config.adoWebhookUrl) {
  console.error('ERROR: ADO_WEBHOOK_URL environment variable is required');
  process.exit(1);
}

// Simple logger
const LOG_LEVELS = { debug: 0, info: 1, warn: 2, error: 3 };
const log = {
  debug: (msg, meta) => LOG_LEVELS[config.logLevel] <= 0 && console.log(`[DEBUG] ${msg}`, meta || ''),
  info: (msg, meta) => LOG_LEVELS[config.logLevel] <= 1 && console.log(`[INFO] ${msg}`, meta || ''),
  warn: (msg, meta) => LOG_LEVELS[config.logLevel] <= 2 && console.warn(`[WARN] ${msg}`, meta || ''),
  error: (msg, meta) => LOG_LEVELS[config.logLevel] <= 3 && console.error(`[ERROR] ${msg}`, meta || ''),
};

/**
 * Verify HMAC-SHA256 signature
 * @param {string} payload - Request body as string
 * @param {string} signature - Signature header value (format: "sha256=<hash>")
 * @param {string} secret - Shared secret
 * @returns {boolean} True if signature is valid
 */
function verifySignature(payload, signature, secret) {
  if (!signature || !signature.startsWith('sha256=')) {
    return false;
  }

  const receivedHash = signature.substring(7); // Remove "sha256=" prefix
  const expectedHash = crypto
    .createHmac('sha256', secret)
    .update(payload)
    .digest('hex');

  // Constant-time comparison to prevent timing attacks
  return crypto.timingSafeEqual(
    Buffer.from(receivedHash, 'hex'),
    Buffer.from(expectedHash, 'hex')
  );
}

/**
 * Forward webhook to Azure DevOps
 * @param {string} payload - Request body
 * @param {Object} headers - Original headers
 * @returns {Promise<{statusCode: number, body: string}>}
 */
function forwardToAzureDevOps(payload, headers) {
  return new Promise((resolve, reject) => {
    const url = new URL(config.adoWebhookUrl);
    const protocol = url.protocol === 'https:' ? https : http;

    const options = {
      hostname: url.hostname,
      port: url.port || (url.protocol === 'https:' ? 443 : 80),
      path: url.pathname + url.search,
      method: 'POST',
      headers: {
        'Content-Type': headers['content-type'] || 'application/json',
        'Content-Length': Buffer.byteLength(payload),
        'User-Agent': 'webhook-validation-proxy/1.0',
      },
      timeout: 30000, // 30 second timeout
    };

    const req = protocol.request(options, (res) => {
      let body = '';
      res.on('data', (chunk) => (body += chunk));
      res.on('end', () => {
        resolve({
          statusCode: res.statusCode,
          body: body,
        });
      });
    });

    req.on('error', (err) => {
      reject(err);
    });

    req.on('timeout', () => {
      req.destroy();
      reject(new Error('Request to Azure DevOps timed out'));
    });

    req.write(payload);
    req.end();
  });
}

/**
 * HTTP request handler
 */
const server = http.createServer(async (req, res) => {
  const startTime = Date.now();

  // CORS headers (adjust in production)
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, X-Hub-Signature-256');

  // Handle OPTIONS preflight
  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }

  // Only accept POST to /webhook
  if (req.method !== 'POST' || req.url !== '/webhook') {
    log.warn(`Invalid request: ${req.method} ${req.url}`);
    res.writeHead(404, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: 'Not found' }));
    return;
  }

  // Read request body
  let body = '';
  req.on('data', (chunk) => (body += chunk));

  req.on('end', async () => {
    const signature = req.headers['x-hub-signature-256'];

    log.debug('Received webhook request', {
      bodyLength: body.length,
      hasSignature: !!signature,
    });

    // Verify signature
    if (!verifySignature(body, signature, config.secret)) {
      const elapsed = Date.now() - startTime;
      log.warn('Signature verification failed', { elapsed });

      res.writeHead(403, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({
        error: 'Signature verification failed',
        message: 'Invalid or missing X-Hub-Signature-256 header',
      }));
      return;
    }

    log.info('Signature verified, forwarding to Azure DevOps');

    // Forward to Azure DevOps
    try {
      const result = await forwardToAzureDevOps(body, req.headers);
      const elapsed = Date.now() - startTime;

      log.info('Forwarded to Azure DevOps', {
        statusCode: result.statusCode,
        elapsed,
      });

      res.writeHead(result.statusCode, { 'Content-Type': 'application/json' });
      res.end(result.body);
    } catch (err) {
      const elapsed = Date.now() - startTime;
      log.error('Failed to forward to Azure DevOps', {
        error: err.message,
        elapsed,
      });

      res.writeHead(502, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({
        error: 'Bad Gateway',
        message: 'Failed to forward request to Azure DevOps',
      }));
    }
  });

  req.on('error', (err) => {
    log.error('Request error', { error: err.message });
    res.writeHead(400, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: 'Bad Request' }));
  });
});

// Start server
server.listen(config.port, () => {
  log.info(`Webhook validation proxy listening on port ${config.port}`);
  log.info(`Forwarding to: ${config.adoWebhookUrl}`);
  log.info('Ready to receive webhooks at POST /webhook');
});

// Graceful shutdown
process.on('SIGTERM', () => {
  log.info('SIGTERM received, shutting down gracefully');
  server.close(() => {
    log.info('Server closed');
    process.exit(0);
  });
});

process.on('SIGINT', () => {
  log.info('SIGINT received, shutting down gracefully');
  server.close(() => {
    log.info('Server closed');
    process.exit(0);
  });
});
