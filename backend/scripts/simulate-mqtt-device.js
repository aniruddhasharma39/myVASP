/**
 * ESP32 AWS IoT Core MQTT Simulator
 * Simulates the ESP32 device listening on topic attendance/enroll and replying on attendance/enroll/result
 */
const fs = require('fs');
const path = require('path');
const mqtt = require('mqtt');
const { defaultProvider } = require('@aws-sdk/credential-provider-node');
const { createPresignedUrl } = require('../src/modules/mqtt/awsSigV4');
require('dotenv').config();

const endpoint = process.env.AWS_IOT_ENDPOINT;
const region = process.env.AWS_REGION || 'ap-south-1';
const caPath = process.env.AWS_IOT_CA_PATH;
const certPath = process.env.AWS_IOT_DEVICE_CERT_PATH;
const keyPath = process.env.AWS_IOT_DEVICE_KEY_PATH;

async function startSimulator() {
  if (!endpoint || endpoint.includes('your-iot-endpoint')) {
    console.log('[ESP32 Simulator] Please configure AWS_IOT_ENDPOINT in .env.');
    process.exit(1);
  }

  let client = null;
  const clientId = `esp32_device_simulator_${Math.random().toString(16).substring(2, 8)}`;

  // Mode 1: Connect using X.509 certificates if provided
  if (caPath && certPath && keyPath && fs.existsSync(caPath) && fs.existsSync(certPath) && fs.existsSync(keyPath)) {
    console.log('[ESP32 Simulator] Using X.509 device certificates for MQTTS (port 8883)...');
    client = mqtt.connect(`mqtts://${endpoint}:8883`, {
      key: fs.readFileSync(keyPath),
      cert: fs.readFileSync(certPath),
      ca: fs.readFileSync(caPath),
      clientId,
      protocol: 'mqtts',
      port: 8883,
      rejectUnauthorized: true
    });
  } else {
    // Mode 2: Connect using AWS IAM credentials (SigV4 WebSockets)
    console.log('[ESP32 Simulator] Connecting using AWS IAM credentials via WebSockets (SigV4)...');
    const credentialProvider = defaultProvider();
    const creds = await credentialProvider().catch((err) => {
      console.error('[ESP32 Simulator] Failed to retrieve AWS credentials:', err.message);
      process.exit(1);
    });

    const presignedUrl = createPresignedUrl({
      endpoint,
      region,
      accessKeyId: creds.accessKeyId,
      secretAccessKey: creds.secretAccessKey,
      sessionToken: creds.sessionToken
    });

    client = mqtt.connect(presignedUrl, { clientId, clean: true });
  }

  client.on('connect', () => {
    console.log('[ESP32 Simulator] Connected to AWS IoT Core.');
    client.subscribe('attendance/enroll', { qos: 1 }, (err) => {
      if (err) {
        console.error('[ESP32 Simulator] Subscription error:', err);
      } else {
        console.log('[ESP32 Simulator] Subscribed to topic "attendance/enroll". Ready for enrollment commands.');
      }
    });
  });

  client.on('message', (topic, message) => {
    if (topic === 'attendance/enroll') {
      try {
        const data = JSON.parse(message.toString());
        console.log('[ESP32 Simulator] Received ENROLL command:', data);

        if (data.command === 'ENROLL') {
          const assignedFpId = Math.floor(Math.random() * 50) + 1; // Fingerprint ID between 1 and 50
          console.log(`[ESP32 Simulator] Simulating finger scan for "${data.user_name}"... (Assigning FP ID: ${assignedFpId})`);

          setTimeout(() => {
            const resultPayload = JSON.stringify({
              status: 'SUCCESS',
              fingerprint_id: assignedFpId,
              db_user_id: data.db_user_id
            });

            client.publish('attendance/enroll/result', resultPayload, { qos: 1 }, () => {
              console.log('[ESP32 Simulator] Published SUCCESS response to attendance/enroll/result:', resultPayload);
            });
          }, 1500);
        }
      } catch (e) {
        console.error('[ESP32 Simulator] Error processing message:', e.message);
      }
    }
  });

  client.on('error', (err) => {
    console.error('[ESP32 Simulator] Error:', err.message);
  });
}

startSimulator();
