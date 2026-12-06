const app = require('./app');
const env = require('./config/env');
const prisma = require('./config/db');
const { initMqtt, getClient } = require('./modules/mqtt/mqtt.client');

async function startServer() {
  // Initialize MQTT broker connection
  try {
    initMqtt();
  } catch (mqttErr) {
    console.warn('MQTT initialization warning:', mqttErr.message);
  }

  // Start HTTP Server
  const server = app.listen(env.port, () => {
    console.log(`================================================`);
    console.log(` Smart Attendance System Backend`);
    console.log(` Environment : ${env.nodeEnv}`);
    console.log(` Server Port : http://localhost:${env.port}`);
    console.log(` Timezone    : ${env.timezone}`);
    console.log(` Max Users   : ${env.maxUsers}`);
    console.log(`================================================`);
  });

  // Graceful Shutdown
  const shutdown = async (signal) => {
    console.log(`\nReceived ${signal}. Shutting down gracefully...`);
    server.close(async () => {
      console.log('HTTP server closed.');
      try {
        const mqttClient = getClient();
        if (mqttClient) {
          mqttClient.end();
          console.log('MQTT client disconnected.');
        }
        await prisma.$disconnect();
        console.log('Database connection closed.');
      } catch (err) {
        console.error('Error during shutdown:', err);
      }
      process.exit(0);
    });
  };

  process.on('SIGTERM', () => shutdown('SIGTERM'));
  process.on('SIGINT', () => shutdown('SIGINT'));
}

startServer().catch((err) => {
  console.error('Fatal server startup error:', err);
  process.exit(1);
});

