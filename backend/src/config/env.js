require('dotenv').config();

const env = {
  port: parseInt(process.env.PORT, 10) || 5000,
  nodeEnv: process.env.NODE_ENV || 'development',
  databaseUrl: process.env.DATABASE_URL,
  jwtSecret: process.env.JWT_SECRET || 'default_jwt_secret_change_me',
  jwtExpiresIn: process.env.JWT_EXPIRES_IN || '7d',
  deviceKey: process.env.DEVICE_KEY || 'esp32_device_secret_key_12345',
  awsIot: {
    endpoint: process.env.AWS_IOT_ENDPOINT,
    region: process.env.AWS_REGION || 'ap-south-1',
    clientId: process.env.AWS_IOT_CLIENT_ID || `smart_attendance_backend_${Math.random().toString(16).substring(2, 8)}`,
    enrollTopic: 'attendance/enroll',
    enrollResultTopic: 'attendance/enroll/result',
    punchTopic: 'attendance/punch'
  },
  maxUsers: parseInt(process.env.MAX_USERS, 10) || 50,
  workingDays: process.env.WORKING_DAYS || 'ALL_DAYS',
  timezone: process.env.TIMEZONE || 'Asia/Kolkata'
};

module.exports = env;
