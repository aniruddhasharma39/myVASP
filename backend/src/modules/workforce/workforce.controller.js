const workforceService = require('./workforce.service');
const { sendSuccess } = require('../../utils/response');

async function getTodaySession(req, res, next) {
  try {
    const data = await workforceService.getTodaySession(req.user.id);
    return sendSuccess(res, data);
  } catch (err) {
    next(err);
  }
}

async function checkIn(req, res, next) {
  try {
    const session = await workforceService.checkIn(req.user, req.body?.source || 'WEB');
    return sendSuccess(res, session, 201, 'Checked in successfully.');
  } catch (err) {
    next(err);
  }
}

async function checkOut(req, res, next) {
  try {
    const session = await workforceService.checkOut(req.user);
    return sendSuccess(res, session, 200, 'Checked out successfully.');
  } catch (err) {
    next(err);
  }
}

async function getAttendanceHistory(req, res, next) {
  try {
    const now = new Date();
    const year = req.query.year || now.getUTCFullYear();
    const month = req.query.month || now.getUTCMonth() + 1;
    const targetUserId =
      req.user.role === 'ADMIN' && req.query.user_id ? req.query.user_id : req.user.id;
    const list = await workforceService.getMonthlyAttendanceHistory(targetUserId, year, month);
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function createContribution(req, res, next) {
  try {
    const contrib = await workforceService.createOrSubmitContribution(req.user, req.body);
    return sendSuccess(
      res,
      contrib,
      201,
      contrib.is_draft ? 'Draft saved.' : 'Daily work contribution submitted.'
    );
  } catch (err) {
    next(err);
  }
}

async function listContributions(req, res, next) {
  try {
    const list = await workforceService.listContributions(req.user, req.query);
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function createException(req, res, next) {
  try {
    const exc = await workforceService.createException(req.user, req.body);
    return sendSuccess(res, exc, 201, 'Exception request submitted for review.');
  } catch (err) {
    next(err);
  }
}

async function listExceptions(req, res, next) {
  try {
    const list = await workforceService.listExceptions(req.user);
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function reviewException(req, res, next) {
  try {
    const exc = await workforceService.reviewException(req.user, req.params.id, req.body);
    return sendSuccess(res, exc, 200, 'Exception request reviewed.');
  } catch (err) {
    next(err);
  }
}

async function getNotifications(req, res, next) {
  try {
    const list = await workforceService.getMyNotifications(req.user);
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function markNotificationRead(req, res, next) {
  try {
    const notif = await workforceService.markNotificationRead(req.user, req.params.id);
    return sendSuccess(res, notif);
  } catch (err) {
    next(err);
  }
}

async function registerFcmToken(req, res, next) {
  try {
    const rec = await workforceService.registerFcmToken(req.user, req.body);
    return sendSuccess(res, rec, 200, 'FCM token registered.');
  } catch (err) {
    next(err);
  }
}

module.exports = {
  getTodaySession,
  checkIn,
  checkOut,
  getAttendanceHistory,
  createContribution,
  listContributions,
  createException,
  listExceptions,
  reviewException,
  getNotifications,
  markNotificationRead,
  registerFcmToken
};
