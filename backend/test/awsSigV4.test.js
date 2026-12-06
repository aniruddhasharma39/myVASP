const assert = require('assert');
const { createPresignedUrl } = require('../src/modules/mqtt/awsSigV4');

console.log('--- Testing AWS IoT SigV4 Presigner ---');

const url = createPresignedUrl({
  endpoint: 'example-ats.iot.ap-south-1.amazonaws.com',
  region: 'ap-south-1',
  accessKeyId: 'AKIAIOSFODNN7EXAMPLE',
  secretAccessKey: 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY',
  sessionToken: 'test-session-token'
});

console.log('Generated Presigned URL:', url);

assert.ok(url.startsWith('wss://example-ats.iot.ap-south-1.amazonaws.com/mqtt?'));
assert.ok(url.includes('X-Amz-Algorithm=AWS4-HMAC-SHA256'));
assert.ok(url.includes('X-Amz-Credential=AKIAIOSFODNN7EXAMPLE'));
assert.ok(url.includes('X-Amz-Signature='));
assert.ok(url.includes('X-Amz-Security-Token=test-session-token'));

console.log('AWS IoT SigV4 Presigner test passed successfully!\n');

