const assert = require('assert');
const enrollmentManager = require('../src/modules/mqtt/enrollment.manager');

console.log('--- Testing Enrollment Manager ---');

const testUserId = 'test-uuid-1234';

// Test 1: Start Mapping
const session = enrollmentManager.startMapping(testUserId, 'Jane Doe');
assert.strictEqual(session.userId, testUserId);
assert.strictEqual(session.status, 'waiting');

// Test 2: Check Status
const initialStatus = enrollmentManager.getStatus(testUserId);
assert.strictEqual(initialStatus.status, 'waiting');
console.log('Initial mapping status:', initialStatus.status);

// Test 3: Receive Result Success
enrollmentManager.handleResult({
  status: 'SUCCESS',
  fingerprint_id: 7,
  db_user_id: testUserId
});

const successStatus = enrollmentManager.getStatus(testUserId);
assert.strictEqual(successStatus.status, 'success');
assert.strictEqual(successStatus.fingerprint_id, 7);
console.log('Post-result status:', successStatus);

// Test 4: Failed Result
const failedUserId = 'test-failed-uuid';
enrollmentManager.startMapping(failedUserId, 'Failed User');
enrollmentManager.handleResult({
  status: 'FAILED',
  db_user_id: failedUserId,
  reason: 'Sensor read error'
});
const failedStatus = enrollmentManager.getStatus(failedUserId);
assert.strictEqual(failedStatus.status, 'failed');
assert.strictEqual(failedStatus.reason, 'Sensor read error');
console.log('Failed session status:', failedStatus);

console.log('All Enrollment Manager unit tests passed successfully!\n');

