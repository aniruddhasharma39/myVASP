const express = require('express');
const workforceController = require('./workforce.controller');
const { authenticate, authorize } = require('../../middleware/auth');

const router = express.Router();

router.use(authenticate);

// Attendance Sessions & Checkout Validation
router.get('/attendance/today', workforceController.getTodaySession);
router.post('/attendance/check-in', workforceController.checkIn);
router.post('/attendance/check-out', workforceController.checkOut);
router.get('/attendance/history', workforceController.getAttendanceHistory);

// Daily Contributions
router.get('/contributions', workforceController.listContributions);
router.post('/contributions', workforceController.createContribution);

// Attendance Exceptions
router.get('/exceptions', workforceController.listExceptions);
router.post('/exceptions', workforceController.createException);
router.patch('/exceptions/:id/review', authorize('ADMIN'), workforceController.reviewException);

// Notifications & FCM Push Tokens
router.get('/notifications', workforceController.getNotifications);
router.patch('/notifications/:id/read', workforceController.markNotificationRead);
router.post('/fcm-token', workforceController.registerFcmToken);

module.exports = router;
