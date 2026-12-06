const prisma = require('../../config/db');
const env = require('../../config/env');
const { calculateAttendanceStats, getLocalDateString } = require('../../utils/attendanceCalculator');

async function getProfile(userId) {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: {
      id: true,
      name: true,
      email: true,
      role: true,
      registration_status: true,
      fingerprint_id: true,
      accepted_at: true,
      created_at: true
    }
  });

  if (!user) {
    const error = new Error('User not found.');
    error.statusCode = 404;
    error.code = 'NOT_FOUND';
    throw error;
  }

  // Calculate stats for current month
  const now = new Date();
  const localDateStr = getLocalDateString(now, env.timezone);
  const [currentYear, currentMonth] = localDateStr.split('-').map(Number);

  const monthConfig = await prisma.monthConfig.findUnique({
    where: {
      year_month: {
        year: currentYear,
        month: currentMonth
      }
    }
  });

  const punches = await prisma.attendance.findMany({
    where: { user_id: userId },
    orderBy: { punch_time: 'desc' }
  });

  const stats = calculateAttendanceStats({
    acceptedAt: user.accepted_at || user.created_at,
    punches,
    year: currentYear,
    month: currentMonth,
    monthConfig,
    timezone: env.timezone
  });

  return {
    ...user,
    attendance_stats: stats
  };
}

async function getAttendanceList(userId, { limit = 100, page = 1 } = {}) {
  const skip = (Math.max(1, page) - 1) * limit;

  const [total, records] = await Promise.all([
    prisma.attendance.count({ where: { user_id: userId } }),
    prisma.attendance.findMany({
      where: { user_id: userId },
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

async function getAttendanceStats(userId, { year, month }) {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: { id: true, accepted_at: true, created_at: true }
  });

  if (!user) {
    const error = new Error('User not found.');
    error.statusCode = 404;
    error.code = 'NOT_FOUND';
    throw error;
  }

  const targetYear = parseInt(year, 10);
  const targetMonth = parseInt(month, 10);

  const monthConfig = await prisma.monthConfig.findUnique({
    where: {
      year_month: {
        year: targetYear,
        month: targetMonth
      }
    }
  });

  const punches = await prisma.attendance.findMany({
    where: { user_id: userId }
  });

  return calculateAttendanceStats({
    acceptedAt: user.accepted_at || user.created_at,
    punches,
    year: targetYear,
    month: targetMonth,
    monthConfig,
    timezone: env.timezone
  });
}

module.exports = {
  getProfile,
  getAttendanceList,
  getAttendanceStats
};

