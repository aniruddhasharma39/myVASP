const express = require('express');
const employeeController = require('./employee.controller');
const { authenticate, authorize } = require('../../middleware/auth');

const router = express.Router();

// All employee routes require authentication
router.use(authenticate);

router.get('/profile', employeeController.getProfile);
router.get('/attendance', employeeController.getAttendanceList);
router.get('/attendance/stats', employeeController.getAttendanceStats);

module.exports = router;

