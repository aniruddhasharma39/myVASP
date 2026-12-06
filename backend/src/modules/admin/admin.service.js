const prisma = require('../../config/db');
const env = require('../../config/env');
const { publishEnrollCommand } = require('../mqtt/mqtt.client');
const enrollmentManager = require('../mqtt/enrollment.manager');
const { getLocalDateString, calculateAttendanceStats } = require('../../utils/attendanceCalculator');

/**
 * List all users with PENDING registration status
 */
async function getPendingUsers() {
  return prisma.user.findMany({
    where: { registration_status: 'PENDING' },
    select: {
      id: true,
      name: true,
      email: true,
      role: true,
      registration_status: true,
      created_at: true
    },
    orderBy: { created_at: 'asc' }
  });
}

/**
 * Update registration status (ACCEPTED or REJECTED)
 */
async function updateUserStatus(userId, status) {
  const user = await prisma.user.findUnique({
    where: { id: userId }
  });

  if (!user) {
    const error = new Error('User not found.');
    error.statusCode = 404;
    error.code = 'NOT_FOUND';
    throw error;
  }

  const updateData = {
    registration_status: status
  };

  if (status === 'ACCEPTED' && !user.accepted_at) {
    updateData.accepted_at = new Date();
  }

  const updatedUser = await prisma.user.update({
    where: { id: userId },
    data: updateData,
    select: {
      id: true,
      name: true,
      email: true,
      role: true,
      registration_status: true,
      accepted_at: true,
      fingerprint_id: true
    }
  });

  return updatedUser;
}

/**
 * List all accepted users with their fingerprint_id status
 */
async function getAllUsers() {
  return prisma.user.findMany({
    where: {
      registration_status: 'ACCEPTED'
    },
    select: {
      id: true,
      name: true,
      email: true,
      role: true,
      fingerprint_id: true,
      registration_status: true,
      accepted_at: true,
      created_at: true
    },
    orderBy: [
      { name: 'asc' }
    ]
  });
}

/**
 * Remove fingerprint_id from a user
 */
async function unmapUserFingerprint(userId) {
  const user = await prisma.user.findUnique({ where: { id: userId } });
  if (!user) {
    const error = new Error('User not found.');
    error.statusCode = 404;
    throw error;
  }
  return prisma.user.update({
    where: { id: userId },
    data: { fingerprint_id: null }
  });
}

/**
 * List accepted users with no fingerprint_id
 */
async function getUnmappedUsers() {
  return prisma.user.findMany({
    where: {
      registration_status: 'ACCEPTED',
      fingerprint_id: null
    },
    select: {
      id: true,
      name: true,
      email: true,
      role: true,
      registration_status: true,
      accepted_at: true,
      created_at: true
    },
    orderBy: { created_at: 'asc' }
  });
}

/**
 * Start enrollment / mapping for a user via MQTT
 */
async function startUserMapping(userId) {
  const user = await prisma.user.findUnique({
    where: { id: userId }
  });

  if (!user) {
    const error = new Error('User not found.');
    error.statusCode = 404;
    error.code = 'NOT_FOUND';
    throw error;
  }

  if (user.registration_status !== 'ACCEPTED') {
    const error = new Error('User must be in ACCEPTED status to be mapped to a fingerprint.');
    error.statusCode = 400;
    error.code = 'INVALID_STATUS';
    throw error;
  }

  // Start in-memory mapping session with 2 minute timeout
  const session = enrollmentManager.startMapping(user.id, user.name);

  // Publish MQTT command to topic attendance/enroll
  try {
    await publishEnrollCommand(user.id, user.name);
  } catch (err) {
    console.error('MQTT publish warning:', err.message);
  }

  return {
    userId: user.id,
    userName: user.name,
    status: session.status,
    timeoutInSeconds: 120
  };
}

/**
 * Check mapping status for a user
 */
function getMappingStatus(userId) {
  return enrollmentManager.getStatus(userId);
}

/**
 * Master attendance list for all employees, filterable by date and employee
 */
async function getMasterAttendance({ date, user_id, page = 1, limit = 50 }) {
  const where = {};

  if (user_id) {
    where.user_id = user_id;
  }

  if (date) {
    // date in YYYY-MM-DD
    // Filter between start and end of that day in Asia/Kolkata
    // We can filter by computing UTC range for that local day
    const dayStart = new Date(`${date}T00:00:00+05:30`);
    const dayEnd = new Date(`${date}T23:59:59.999+05:30`);

    where.punch_time = {
      gte: dayStart,
      lte: dayEnd
    };
  }

  const skip = (Math.max(1, page) - 1) * limit;

  const [total, records] = await Promise.all([
    prisma.attendance.count({ where }),
    prisma.attendance.findMany({
      where,
      include: {
        user: {
          select: {
            id: true,
            name: true,
            email: true,
            fingerprint_id: true
          }
        }
      },
      orderBy: { punch_time: 'desc' },
      skip,
      take: limit
    })
  ]);

  return {
    total,
    page,
    limit,
    records
  };
}

/**
 * Manual attendance feed by admin
 */
async function addManualAttendance({ user_id, punch_time }) {
  const user = await prisma.user.findUnique({
    where: { id: user_id }
  });

  if (!user) {
    const error = new Error('User not found.');
    error.statusCode = 404;
    error.code = 'NOT_FOUND';
    throw error;
  }

  const punchDate = new Date(punch_time);
  if (isNaN(punchDate.getTime())) {
    const error = new Error('Invalid ISO 8601 punch_time timestamp.');
    error.statusCode = 400;
    error.code = 'INVALID_TIMESTAMP';
    throw error;
  }

  // Idempotent or upsert
  const attendance = await prisma.attendance.upsert({
    where: {
      user_id_punch_time: {
        user_id,
        punch_time: punchDate
      }
    },
    update: {},
    create: {
      user_id,
      punch_time: punchDate,
      sync_status: 'LIVE',
      is_manual: true
    },
    include: {
      user: {
        select: { id: true, name: true, email: true }
      }
    }
  });

  return attendance;
}

/**
 * Get or configure month details (holidays, half-days, punch limits, schedule windows)
 */
async function getMonthConfig(year, month) {
  const y = parseInt(year, 10);
  const m = parseInt(month, 10);

  const config = await prisma.monthConfig.findUnique({
    where: {
      year_month: {
        year: y,
        month: m
      }
    }
  });

  if (!config) {
    return {
      year: y,
      month: m,
      work_start_time: '09:00',
      work_end_time: '18:00',
      punch_time_limit: '09:30',
      arrival_window_start: '08:30',
      arrival_window_end: '10:30',
      departure_window_start: '17:30',
      departure_window_end: '20:00',
      half_day_cutoff: '13:00',
      working_hours: 8.0,
      holidays: [],
      half_days: [],
      working_days_pattern: env.workingDays || 'ALL_DAYS',
      schedule_overrides: {}
    };
  }

  return config;
}

async function upsertMonthConfig({
  year,
  month,
  work_start_time = '09:00',
  work_end_time = '18:00',
  punch_time_limit = '09:30',
  arrival_window_start = '08:30',
  arrival_window_end = '10:30',
  departure_window_start = '17:30',
  departure_window_end = '20:00',
  half_day_cutoff = '13:00',
  working_hours = 8.0,
  holidays = [],
  half_days = [],
  working_days_pattern = 'ALL_DAYS',
  schedule_overrides = {}
}) {
  const y = parseInt(year, 10);
  const m = parseInt(month, 10);

  const config = await prisma.monthConfig.upsert({
    where: {
      year_month: {
        year: y,
        month: m
      }
    },
    update: {
      work_start_time,
      work_end_time,
      punch_time_limit,
      arrival_window_start,
      arrival_window_end,
      departure_window_start,
      departure_window_end,
      half_day_cutoff,
      working_hours: parseFloat(working_hours) || 8.0,
      holidays,
      half_days,
      working_days_pattern,
      schedule_overrides
    },
    create: {
      year: y,
      month: m,
      work_start_time,
      work_end_time,
      punch_time_limit,
      arrival_window_start,
      arrival_window_end,
      departure_window_start,
      departure_window_end,
      half_day_cutoff,
      working_hours: parseFloat(working_hours) || 8.0,
      holidays,
      half_days,
      working_days_pattern,
      schedule_overrides
    }
  });

  return config;
}

/**
 * Format a Date to local HH:mm AM/PM string in Asia/Kolkata
 */
function formatLocalTime(date, timezone = 'Asia/Kolkata') {
  if (!date) return null;
  return new Intl.DateTimeFormat('en-US', {
    timeZone: timezone,
    hour: '2-digit',
    minute: '2-digit',
    hour12: true
  }).format(new Date(date));
}

/**
 * Daily report for who came, arrival/departure times, and who did not (absent)
 */
async function getDailyReport(dateStr) {
  const targetDate = dateStr || getLocalDateString(new Date(), 'Asia/Kolkata');
  const [yearStr, monthStr, dayStr] = targetDate.split('-');
  const year = parseInt(yearStr, 10);
  const month = parseInt(monthStr, 10);
  const day = parseInt(dayStr, 10);

  // Get month configuration
  const monthConfig = await getMonthConfig(year, month);
  const holidays = new Set(Array.isArray(monthConfig.holidays) ? monthConfig.holidays : []);
  const halfDays = new Set(Array.isArray(monthConfig.half_days) ? monthConfig.half_days : []);

  // Sundays are working by default unless explicitly added to holidays
  const isHoliday = holidays.has(targetDate);
  const isHalfDay = halfDays.has(targetDate);

  // Get all active / accepted employees
  const employees = await prisma.user.findMany({
    where: {
      registration_status: 'ACCEPTED'
    },
    select: {
      id: true,
      name: true,
      email: true,
      role: true,
      fingerprint_id: true,
      accepted_at: true
    },
    orderBy: { name: 'asc' }
  });

  // Query all punches on that target date
  const dayStart = new Date(`${targetDate}T00:00:00+05:30`);
  const dayEnd = new Date(`${targetDate}T23:59:59.999+05:30`);

  const attendanceRecords = await prisma.attendance.findMany({
    where: {
      punch_time: {
        gte: dayStart,
        lte: dayEnd
      }
    },
    orderBy: { punch_time: 'asc' }
  });

  // Group punches by user_id
  const punchesByUser = {};
  attendanceRecords.forEach((att) => {
    if (!punchesByUser[att.user_id]) punchesByUser[att.user_id] = [];
    punchesByUser[att.user_id].push(att);
  });

  let presentCount = 0;
  let absentCount = 0;
  let lateCount = 0;
  let halfDayCount = 0;

  const arrivalLimit = monthConfig.arrival_window_end || monthConfig.punch_time_limit || '09:30';
  const [arrLimH, arrLimM] = arrivalLimit.split(':').map(Number);
  const arrivalLimitMinutes = arrLimH * 60 + arrLimM;

  const halfDayCutoff = monthConfig.half_day_cutoff || '13:00';
  const [hdH, hdM] = halfDayCutoff.split(':').map(Number);
  const halfDayCutoffMinutes = hdH * 60 + hdM;

  const employeeReports = employees.map((emp) => {
    const userPunches = punchesByUser[emp.id] || [];
    const punchCount = userPunches.length;

    if (punchCount === 0) {
      let status = 'ABSENT';
      if (isHoliday) status = 'HOLIDAY';
      else absentCount++;

      return {
        id: emp.id,
        name: emp.name,
        email: emp.email,
        role: emp.role,
        fingerprint_id: emp.fingerprint_id,
        status,
        first_punch: null,
        last_punch: null,
        punch_count: 0,
        hours_worked: '0.0 hrs',
        is_late: false,
        punches: []
      };
    }

    // Has punches
    presentCount++;
    const firstPunchDate = new Date(userPunches[0].punch_time);
    const lastPunchDate = new Date(userPunches[punchCount - 1].punch_time);

    // Compute first punch local minutes
    const localFirstStr = new Intl.DateTimeFormat('en-GB', {
      timeZone: 'Asia/Kolkata',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false
    }).format(firstPunchDate);
    const [firstH, firstM] = localFirstStr.split(':').map(Number);
    const firstMinutes = firstH * 60 + firstM;

    const isLate = firstMinutes > arrivalLimitMinutes;
    if (isLate) lateCount++;

    // Duration in hours
    const durationMs = lastPunchDate.getTime() - firstPunchDate.getTime();
    const durationHours = Math.round((durationMs / (1000 * 60 * 60)) * 10) / 10;

    let status = 'PRESENT';
    if (isLate) {
      status = 'LATE';
    }
    if (isHalfDay || firstMinutes >= halfDayCutoffMinutes || (punchCount > 1 && durationHours < 4.0)) {
      status = 'HALF_DAY';
      halfDayCount++;
    }

    return {
      id: emp.id,
      name: emp.name,
      email: emp.email,
      role: emp.role,
      fingerprint_id: emp.fingerprint_id,
      status,
      first_punch: formatLocalTime(firstPunchDate),
      last_punch: punchCount > 1 ? formatLocalTime(lastPunchDate) : formatLocalTime(firstPunchDate),
      punch_count: punchCount,
      hours_worked: `${durationHours.toFixed(1)} hrs`,
      is_late: isLate,
      punches: userPunches.map((p) => formatLocalTime(p.punch_time))
    };
  });

  return {
    date: targetDate,
    summary: {
      total_employees: employees.length,
      present_count: presentCount,
      absent_count: absentCount,
      late_count: lateCount,
      half_day_count: halfDayCount,
      is_holiday: isHoliday,
      is_sunday: false
    },
    month_config: {
      work_start_time: monthConfig.work_start_time,
      work_end_time: monthConfig.work_end_time,
      arrival_window_end: arrivalLimit,
      half_day_cutoff: halfDayCutoff
    },
    employees: employeeReports
  };
}

/**
 * Monthly salary report: total working days, present days, half days, and salary attendance %
 */
async function getMonthlySalaryReport(year, month) {
  const y = parseInt(year, 10);
  const m = parseInt(month, 10);

  const monthConfig = await getMonthConfig(y, m);
  const holidays = new Set(Array.isArray(monthConfig.holidays) ? monthConfig.holidays : []);
  const halfDays = new Set(Array.isArray(monthConfig.half_days) ? monthConfig.half_days : []);

  // Compute total potential working days in this month
  const daysInMonth = new Date(Date.UTC(y, m, 0)).getUTCDate();
  let totalWorkingDaysInMonth = 0;
  for (let day = 1; day <= daysInMonth; day++) {
    const dateStr = `${y}-${String(m).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
    if (holidays.has(dateStr)) continue; // Non-working / Holiday off
    totalWorkingDaysInMonth += halfDays.has(dateStr) ? 0.5 : 1.0;
  }

  // Fetch all accepted employees
  const employees = await prisma.user.findMany({
    where: { registration_status: 'ACCEPTED' },
    select: {
      id: true,
      name: true,
      email: true,
      role: true,
      fingerprint_id: true,
      accepted_at: true
    },
    orderBy: { name: 'asc' }
  });

  // Fetch all punches for this month
  const monthStart = new Date(Date.UTC(y, m - 1, 1, 0, 0, 0));
  const monthEnd = new Date(Date.UTC(y, m, 0, 23, 59, 59, 999));

  const allPunches = await prisma.attendance.findMany({
    where: {
      punch_time: {
        gte: monthStart,
        lte: monthEnd
      }
    },
    select: {
      user_id: true,
      punch_time: true
    }
  });

  const punchesByUser = {};
  allPunches.forEach((p) => {
    if (!punchesByUser[p.user_id]) punchesByUser[p.user_id] = [];
    punchesByUser[p.user_id].push(p);
  });

  const employeeSummaries = employees.map((emp) => {
    const stats = calculateAttendanceStats({
      acceptedAt: emp.accepted_at,
      punches: punchesByUser[emp.id] || [],
      year: y,
      month: m,
      monthConfig
    });

    return {
      id: emp.id,
      name: emp.name,
      email: emp.email,
      role: emp.role,
      fingerprint_id: emp.fingerprint_id,
      total_working_days: totalWorkingDaysInMonth,
      effective_working_days: stats.workingDays,
      present_days: stats.presentDays,
      absent_days: stats.absentDays,
      attendance_percentage: stats.percentage
    };
  });

  return {
    year: y,
    month: m,
    total_working_days: totalWorkingDaysInMonth,
    working_hours_per_day: monthConfig.working_hours || 8.0,
    total_working_hours: totalWorkingDaysInMonth * (monthConfig.working_hours || 8.0),
    employees: employeeSummaries
  };
}

/**
 * Fetch live push notifications / activity feed
 */
async function getNotifications(limit = 50) {
  return prisma.notification.findMany({
    take: parseInt(limit, 10) || 50,
    orderBy: { timestamp: 'desc' }
  });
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

