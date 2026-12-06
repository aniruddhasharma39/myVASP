const prisma = require('../../config/db');
const { notifyDelayedPunchIfApplicable } = require('../../utils/fcmSender');

async function recordPunch({ fingerprint_id, timestamp, sync_status }) {
  const numericFpId = parseInt(fingerprint_id, 10);

  // Look up user by fingerprint_id
  const user = await prisma.user.findUnique({
    where: { fingerprint_id: numericFpId }
  });

  if (!user) {
    const error = new Error(`Unknown fingerprint ID: ${numericFpId}`);
    error.statusCode = 404;
    error.code = 'FINGERPRINT_NOT_FOUND';
    throw error;
  }

  const punchDate = new Date(timestamp);
  if (isNaN(punchDate.getTime())) {
    const error = new Error('Invalid ISO 8601 timestamp.');
    error.statusCode = 400;
    error.code = 'INVALID_TIMESTAMP';
    throw error;
  }

  // Idempotent insertion: If same fingerprint_id and timestamp arrive twice,
  // store it once and return 200 (handles offline retry)
  const attendance = await prisma.attendance.upsert({
    where: {
      user_id_punch_time: {
        user_id: user.id,
        punch_time: punchDate
      }
    },
    update: {
      // Do not overwrite existing record
    },
    create: {
      user_id: user.id,
      punch_time: punchDate,
      sync_status: sync_status === 'OFFLINE_SYNCED' ? 'OFFLINE_SYNCED' : 'LIVE',
      is_manual: false
    }
  });

  // Calculate local time for notifications
  const { getLocalDateString } = require('../../utils/attendanceCalculator');
  const dateStr = getLocalDateString(punchDate, 'Asia/Kolkata');
  const timeFormatter = new Intl.DateTimeFormat('en-US', {
    timeZone: 'Asia/Kolkata',
    hour: '2-digit',
    minute: '2-digit',
    hour12: true
  });
  const timeFormatted = timeFormatter.format(punchDate);

  // Check how many punches exist for this user on this calendar day
  const startOfDay = new Date(`${dateStr}T00:00:00.000+05:30`);
  const endOfDay = new Date(`${dateStr}T23:59:59.999+05:30`);

  const dayPunchesCount = await prisma.attendance.count({
    where: {
      user_id: user.id,
      punch_time: {
        gte: startOfDay,
        lte: endOfDay
      }
    }
  });

  const isEntry = dayPunchesCount <= 1;
  const notifType = isEntry ? 'ENTERED' : 'EXITED';

  // Sync AttendanceSession for today
  try {
    const existingSession = await prisma.attendanceSession.findUnique({
      where: { user_id_session_date: { user_id: user.id, session_date: dateStr } },
      include: {
        contributions: { where: { is_draft: false } },
        exceptions: { where: { status: 'APPROVED' } }
      }
    });

    if (!existingSession) {
      await prisma.attendanceSession.create({
        data: {
          user_id: user.id,
          session_date: dateStr,
          check_in_time: punchDate,
          status: 'CHECKED_IN',
          source: 'DEVICE'
        }
      });
    } else if (existingSession.status !== 'CHECKED_OUT') {
      const canCheckout =
        existingSession.contributions.length > 0 || existingSession.exceptions.length > 0;
      await prisma.attendanceSession.update({
        where: { id: existingSession.id },
        data: canCheckout
          ? { check_out_time: punchDate, status: 'CHECKED_OUT' }
          : { attempted_checkout_time: punchDate }
      });
    }
  } catch (sessErr) {
    console.warn('[AttendanceSession Sync Error]', sessErr.message);
  }
  const notifMessage = isEntry
    ? `${user.name} entered at ${timeFormatted}.`
    : `${user.name} exited at ${timeFormatted}.`;

  try {
    await prisma.notification.create({
      data: {
        user_id: user.id,
        user_name: user.name,
        type: notifType,
        message: notifMessage,
        timestamp: punchDate
      }
    });
    console.log(`[PUSH NOTIFICATION] ${notifMessage}`);
  } catch (notifErr) {
    console.warn('[Notification Error]', notifErr.message);
  }

  await notifyDelayedPunchIfApplicable({
    userName: user.name,
    eventType: isEntry ? 'CHECK_IN' : 'CHECK_OUT',
    punchTime: punchDate
  });

  return {
    attendance_id: attendance.id,
    user_id: user.id,
    user_name: user.name,
    punch_time: attendance.punch_time,
    sync_status: attendance.sync_status,
    event_type: notifType,
    notification: notifMessage
  };
}

module.exports = {
  recordPunch
};

