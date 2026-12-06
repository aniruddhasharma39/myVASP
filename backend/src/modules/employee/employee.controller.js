const employeeService = require('./employee.service');
const { sendSuccess, sendError } = require('../../utils/response');

async function getProfile(req, res, next) {
  try {
    const profile = await employeeService.getProfile(req.user.id);
    return sendSuccess(res, profile);
  } catch (err) {
    next(err);
  }
}

async function getAttendanceList(req, res, next) {
  try {
    const limit = parseInt(req.query.limit, 10) || 50;
    const page = parseInt(req.query.page, 10) || 1;

    const result = await employeeService.getAttendanceList(req.user.id, { limit, page });
    return sendSuccess(res, result);
  } catch (err) {
    next(err);
  }
}

async function getAttendanceStats(req, res, next) {
  try {
    const { year, month } = req.query;
    if (!year || !month) {
      return sendError(res, 'Year and month query parameters are required.', 400, 'VALIDATION_ERROR');
    }

    const stats = await employeeService.getAttendanceStats(req.user.id, { year, month });
    return sendSuccess(res, stats);
  } catch (err) {
    next(err);
  }
}

module.exports = {
  getProfile,
  getAttendanceList,
  getAttendanceStats
};

