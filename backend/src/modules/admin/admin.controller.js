const adminService = require('./admin.service');
const { sendSuccess, sendError } = require('../../utils/response');

async function getPendingUsers(req, res, next) {
  try {
    const users = await adminService.getPendingUsers();
    return sendSuccess(res, users);
  } catch (err) {
    next(err);
  }
}

async function updateUserStatus(req, res, next) {
  try {
    const { id } = req.params;
    const { status } = req.body;

    if (!['ACCEPTED', 'REJECTED'].includes(status)) {
      return sendError(res, "Status must be either 'ACCEPTED' or 'REJECTED'.", 400, 'VALIDATION_ERROR');
    }

    const updatedUser = await adminService.updateUserStatus(id, status);
    return sendSuccess(res, updatedUser, 200, `User status updated to ${status}.`);
  } catch (err) {
    next(err);
  }
}

async function getAllUsers(req, res, next) {
  try {
    const users = await adminService.getAllUsers();
    return sendSuccess(res, users);
  } catch (err) {
    next(err);
  }
}

async function unmapUserFingerprint(req, res, next) {
  try {
    const { id } = req.params;
    const user = await adminService.unmapUserFingerprint(id);
    return sendSuccess(res, user, 200, 'User fingerprint unmapped successfully.');
  } catch (err) {
    next(err);
  }
}

async function getUnmappedUsers(req, res, next) {
  try {
    const users = await adminService.getUnmappedUsers();
    return sendSuccess(res, users);
  } catch (err) {
    next(err);
  }
}

async function startUserMapping(req, res, next) {
  try {
    const { id } = req.params;
    const result = await adminService.startUserMapping(id);
    return sendSuccess(res, result, 200, 'Enrollment mapping session initiated.');
  } catch (err) {
    next(err);
  }
}

async function getMappingStatus(req, res, next) {
  try {
    const { id } = req.params;
    const status = adminService.getMappingStatus(id);
    return sendSuccess(res, status);
  } catch (err) {
    next(err);
  }
}

async function getMasterAttendance(req, res, next) {
  try {
    const { date, user_id, page, limit } = req.query;
    const result = await adminService.getMasterAttendance({
      date,
      user_id,
      page: parseInt(page, 10) || 1,
      limit: parseInt(limit, 10) || 50
    });
    return sendSuccess(res, result);
  } catch (err) {
    next(err);
  }
}

async function addManualAttendance(req, res, next) {
  try {
    const { user_id, punch_time } = req.body;

    if (!user_id || !punch_time) {
      return sendError(res, 'user_id and punch_time (ISO 8601 string) are required.', 400, 'VALIDATION_ERROR');
    }

    const attendance = await adminService.addManualAttendance({ user_id, punch_time });
    return sendSuccess(res, attendance, 201, 'Manual attendance recorded successfully.');
  } catch (err) {
    next(err);
  }
}

async function getMonthConfig(req, res, next) {
  try {
    const { year, month } = req.query;
    if (!year || !month) {
      return sendError(res, 'year and month are required.', 400, 'VALIDATION_ERROR');
    }

    const config = await adminService.getMonthConfig(year, month);
    return sendSuccess(res, config);
  } catch (err) {
    next(err);
  }
}

async function upsertMonthConfig(req, res, next) {
  try {
    const {
      year,
      month,
      work_start_time,
      work_end_time,
      punch_time_limit,
      arrival_window_start,
      arrival_window_end,
      departure_window_start,
      departure_window_end,
      half_day_cutoff,
      working_hours,
      holidays,
      half_days,
      working_days_pattern,
      schedule_overrides
    } = req.body;

    if (!year || !month) {
      return sendError(res, 'year and month are required.', 400, 'VALIDATION_ERROR');
    }

    const config = await adminService.upsertMonthConfig({
      year: parseInt(year, 10),
      month: parseInt(month, 10),
      work_start_time,
      work_end_time,
      punch_time_limit,
      arrival_window_start,
      arrival_window_end,
      departure_window_start,
      departure_window_end,
      half_day_cutoff,
      working_hours,
      holidays: Array.isArray(holidays) ? holidays : [],
      half_days: Array.isArray(half_days) ? half_days : [],
      working_days_pattern,
      schedule_overrides
    });

    return sendSuccess(res, config, 200, 'Month configuration updated successfully.');
  } catch (err) {
    next(err);
  }
}

async function getDailyReport(req, res, next) {
  try {
    const { date } = req.query;
    const report = await adminService.getDailyReport(date);
    return sendSuccess(res, report);
  } catch (err) {
    next(err);
  }
}

async function getMonthlySalaryReport(req, res, next) {
  try {
    const { year, month } = req.query;
    if (!year || !month) {
      return sendError(res, 'year and month are required.', 400, 'VALIDATION_ERROR');
    }
    const report = await adminService.getMonthlySalaryReport(year, month);
    return sendSuccess(res, report);
  } catch (err) {
    next(err);
  }
}

async function getNotifications(req, res, next) {
  try {
    const { limit } = req.query;
    const notifications = await adminService.getNotifications(limit);
    return sendSuccess(res, notifications);
  } catch (err) {
    next(err);
  }
}

module.exports = {
  getPendingUsers,
  updateUserStatus,
  getAllUsers,
  unmapUserFingerprint,
  getUnmappedUsers,
  startUserMapping,
  getMappingStatus,
  getMasterAttendance,
  addManualAttendance,
  getMonthConfig,
  upsertMonthConfig,
  getDailyReport,
  getMonthlySalaryReport,
  getNotifications
};

