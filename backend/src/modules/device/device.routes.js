const express = require('express');
const deviceController = require('./device.controller');

const router = express.Router();

router.post('/punch', deviceController.punch);
router.post('/enroll-result', deviceController.enrollResult);

module.exports = router;

