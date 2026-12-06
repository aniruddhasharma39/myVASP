const crypto = require('crypto');

function hmac(key, str) {
  return crypto.createHmac('sha256', key).update(str, 'utf8').digest();
}

function hash(str) {
  return crypto.createHash('sha256').update(str, 'utf8').digest('hex');
}

function getSignatureKey(key, dateStamp, regionName, serviceName) {
  const kDate = hmac('AWS4' + key, dateStamp);
  const kRegion = hmac(kDate, regionName);
  const kService = hmac(kRegion, serviceName);
  const kSigning = hmac(kService, 'aws4_request');
  return kSigning;
}

/**
 * Generate a SigV4 presigned WebSocket URL for AWS IoT Core
 * @param {Object} params
 * @param {string} params.endpoint - e.g. "xxxxxx-ats.iot.us-east-1.amazonaws.com"
 * @param {string} params.region - e.g. "us-east-1"
 * @param {string} params.accessKeyId
 * @param {string} params.secretAccessKey
 * @param {string} [params.sessionToken] - Required when using temporary IAM role credentials
 * @returns {string} Presigned WebSocket URL
 */
function createPresignedUrl({ endpoint, region, accessKeyId, secretAccessKey, sessionToken }) {
  const time = new Date();
  const dateStamp = time.toISOString().slice(0, 10).replace(/-/g, '');
  const amzdate = dateStamp + 'T' + time.toISOString().slice(11, 19).replace(/:/g, '') + 'Z';

  const method = 'GET';
  const service = 'iotdevicegateway';
  const canonicalUri = '/mqtt';

  const credentialScope = `${dateStamp}/${region}/${service}/aws4_request`;

  const queryParams = [
    ['X-Amz-Algorithm', 'AWS4-HMAC-SHA256'],
    ['X-Amz-Credential', `${accessKeyId}/${credentialScope}`],
    ['X-Amz-Date', amzdate],
    ['X-Amz-SignedHeaders', 'host']
  ];

  if (sessionToken) {
    queryParams.push(['X-Amz-Security-Token', sessionToken]);
  }

  // Sort query parameters alphabetically by key
  queryParams.sort((a, b) => a[0].localeCompare(b[0]));

  const canonicalQueryString = queryParams
    .map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`)
    .join('&');

  const canonicalHeaders = `host:${endpoint}\n`;
  const signedHeaders = 'host';
  const payloadHash = hash('');

  const canonicalRequest = `${method}\n${canonicalUri}\n${canonicalQueryString}\n${canonicalHeaders}\n${signedHeaders}\n${payloadHash}`;
  const stringToSign = `AWS4-HMAC-SHA256\n${amzdate}\n${credentialScope}\n${hash(canonicalRequest)}`;

  const signingKey = getSignatureKey(secretAccessKey, dateStamp, region, service);
  const signature = crypto.createHmac('sha256', signingKey).update(stringToSign, 'utf8').digest('hex');

  return `wss://${endpoint}/mqtt?${canonicalQueryString}&X-Amz-Signature=${signature}`;
}

module.exports = {
  createPresignedUrl
};

