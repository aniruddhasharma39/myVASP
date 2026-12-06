const mqtt = require('mqtt');
const { defaultProvider } = require('@aws-sdk/credential-provider-node');
const env = require('../../config/env');
const prisma = require('../../config/db');
const enrollmentManager = require('./enrollment.manager');
const deviceService = require('../device/device.service');
const { createPresignedUrl } = require('./awsSigV4');

let client = null;
const credentialProvider = defaultProvider();

async function getCredentials() {
  try {
    const creds = await credentialProvider();
    return creds;
  } catch (err) {
    console.warn('[AWS IoT] No AWS credentials discovered (IAM role or env vars):', err.message);
    return null;
  }
}

async function initMqtt() {
  const { endpoint, region, clientId, enrollResultTopic, punchTopic } = env.awsIot;

  if (!endpoint || endpoint.includes('your-iot-endpoint')) {
    console.warn('[AWS IoT] AWS_IOT_ENDPOINT is not configured in .env. MQTT broker connection skipped.');
    return;
  }

  const credentials = await getCredentials();
  if (!credentials) {
    console.warn('[AWS IoT] Could not obtain IAM credentials. MQTT connection paused until AWS credentials or IAM role are configured.');
    return;
  }

  try {
    const presignedUrl = createPresignedUrl({
      endpoint,
      region,
      accessKeyId: credentials.accessKeyId,
      secretAccessKey: credentials.secretAccessKey,
      sessionToken: credentials.sessionToken
    });

    console.log(`[AWS IoT] Connecting to AWS IoT Core via WebSockets (SigV4) at ${endpoint}...`);

    client = mqtt.connect(presignedUrl, {
      clientId,
      reconnectPeriod: 5000,
      connectTimeout: 15000,
      clean: true,
      transformWsUrl: () => {
        // Automatically generate a fresh SigV4 presigned URL on every reconnect
        return createPresignedUrl({
          endpoint,
          region,
          accessKeyId: credentials.accessKeyId,
          secretAccessKey: credentials.secretAccessKey,
          sessionToken: credentials.sessionToken
        });
      }
    });

    client.on('connect', () => {
      console.log(`[AWS IoT] Successfully connected to AWS IoT Core using IAM credentials.`);
      client.subscribe([enrollResultTopic, punchTopic], { qos: 1 }, (err) => {
        if (err) {
          console.error(`[AWS IoT] Failed to subscribe to topics:`, err);
        } else {
          console.log(`[AWS IoT] Subscribed to topics: ${enrollResultTopic}, ${punchTopic}`);
        }
      });
    });

    client.on('message', async (topic, message) => {
      if (topic === enrollResultTopic) {
        try {
          const payload = JSON.parse(message.toString());
          console.log('[AWS IoT] Received enrollment result payload:', payload);

          // Update in-memory state
          enrollmentManager.handleResult(payload);

          // On SUCCESS, update fingerprint_id on the user in PostgreSQL (by UUID or name)
          if (payload.status === 'SUCCESS' && payload.db_user_id && payload.fingerprint_id !== undefined) {
            try {
              const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(payload.db_user_id);
              const user = await prisma.user.findFirst({
                where: isUuid ? { id: payload.db_user_id } : { name: { contains: payload.db_user_id, mode: 'insensitive' } }
              });

              if (user) {
                const fpId = parseInt(payload.fingerprint_id, 10);
                // Clear any other user currently holding this fingerprint slot
                await prisma.user.updateMany({
                  where: { fingerprint_id: fpId, NOT: { id: user.id } },
                  data: { fingerprint_id: null }
                });

                await prisma.user.update({
                  where: { id: user.id },
                  data: { fingerprint_id: fpId }
                });
                console.log(`[AWS IoT] Assigned fingerprint_id ${payload.fingerprint_id} to user ${user.name} (${user.id})`);
              } else {
                console.warn(`[AWS IoT] User not found matching identifier: ${payload.db_user_id}`);
              }
            } catch (dbErr) {
              console.error(`[AWS IoT] Error saving fingerprint_id to DB for user ${payload.db_user_id}:`, dbErr.message);
            }
          }
        } catch (parseErr) {
          console.error('[AWS IoT] Failed to parse enrollment result message:', parseErr.message);
        }
      } else if (topic === punchTopic) {
        try {
          const payload = JSON.parse(message.toString());
          console.log('[AWS IoT] Received punch payload:', payload);

          if (payload.fingerprint_id === undefined || !payload.timestamp) {
            console.warn('[AWS IoT] Invalid punch payload (missing fingerprint_id or timestamp)');
            return;
          }

          const result = await deviceService.recordPunch({
            fingerprint_id: payload.fingerprint_id,
            timestamp: payload.timestamp,
            sync_status: payload.sync_status === 'OFFLINE_SYNCED' ? 'OFFLINE_SYNCED' : 'LIVE'
          });
          console.log(`[AWS IoT] Punch recorded: ${result.user_name} (${result.event_type}) at ${result.punch_time}`);
        } catch (punchErr) {
          console.error('[AWS IoT] Failed to process punch message:', punchErr.message);
        }
      }
    });

    client.on('error', (err) => {
      console.error('[AWS IoT] Client Error:', err.message);
    });

    client.on('offline', () => {
      console.warn('[AWS IoT] Client is offline.');
    });

    client.on('close', () => {
      // Disconnected
    });
  } catch (err) {
    console.error('[AWS IoT] Initialization error:', err.message);
  }
}

function publishEnrollCommand(userId, userName) {
  const { enrollTopic } = env.awsIot;

  const payload = JSON.stringify({
    command: 'ENROLL',
    user_name: userName,
    db_user_id: userId
  });

  if (!client || !client.connected) {
    console.warn(`[AWS IoT] AWS IoT client not connected. Enrollment command for ${userName} (${userId}) not sent over MQTT.`);
    return Promise.resolve();
  }

  return new Promise((resolve, reject) => {
    client.publish(enrollTopic, payload, { qos: 1 }, (err) => {
      if (err) {
        console.error(`[AWS IoT] Failed to publish enroll command to ${enrollTopic}:`, err);
        return reject(err);
      }
      console.log(`[AWS IoT] Published enroll command to ${enrollTopic} for ${userName} (${userId})`);
      resolve();
    });
  });
}

module.exports = {
  initMqtt,
  publishEnrollCommand,
  getClient: () => client
};
