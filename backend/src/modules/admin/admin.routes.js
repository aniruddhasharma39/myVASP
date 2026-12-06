const express = require('express');
const adminController = require('./admin.controller');
const { authenticate, authorize } = require('../../middleware/auth');

const router = express.Router();

// All admin routes require authentication and ADMIN role
router.use(authenticate, authorize('ADMIN'));

// User Approval & Management
router.get('/users', adminController.getAllUsers);
router.get('/users/pending', adminController.getPendingUsers);
router.patch('/users/:id/status', adminController.updateUserStatus);
router.get('/users/unmapped', adminController.getUnmappedUsers);
router.delete('/users/:id/fingerprint', adminController.unmapUserFingerprint);

// Fingerprint Enrollment / Mapping
router.post('/users/:id/enroll', adminController.startUserMapping);
router.get('/users/:id/enroll-status', adminController.getMappingStatus);

// Attendance Management & Monitoring
router.get('/attendance', adminController.getMasterAttendance);
router.post('/attendance/manual', adminController.addManualAttendance);

// Month and Working Calendar Configuration
router.get('/month-config', adminController.getMonthConfig);
router.post('/month-config', adminController.upsertMonthConfig);

// Daily & Monthly Salary Reports
router.get('/daily-report', adminController.getDailyReport);
router.get('/monthly-salary', adminController.getMonthlySalaryReport);

// Push / Live Activity Notifications
router.get('/notifications', adminController.getNotifications);

module.exports = router;

