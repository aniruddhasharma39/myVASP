const fs = require('fs');
const path = require('path');
const { initializeApp, cert, getApps } = require('firebase-admin/app');
const { getMessaging: getAdminMessaging } = require('firebase-admin/messaging');
const prisma = require('../config/db');
const { getLocalDateString } = require('./attendanceCalculator');

let firebaseApp = null;

function getMessaging() {
  if (firebaseApp) {
    return getAdminMessaging(firebaseApp);
  }
  const serviceAccountPath = path.resolve(__dirname, '../../firebase-service-account.json');
  const rawEnv = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;

  let credentialObj = null;
  if (rawEnv) {
    try {
      credentialObj = JSON.parse(rawEnv);
    } catch (e) {
      console.warn('[FCM] Invalid FIREBASE_SERVICE_ACCOUNT_JSON:', e.message);
    }
  } else if (fs.existsSync(serviceAccountPath)) {
    try {
      credentialObj = JSON.parse(fs.readFileSync(serviceAccountPath, 'utf8'));
    } catch (e) {
      console.warn('[FCM] Failed reading firebase-service-account.json:', e.message);
    }
  }

  if (!credentialObj) {
    return null;
  }

  const existing = getApps();
  firebaseApp =
    existing.length === 0
      ? initializeApp({ credential: cert(credentialObj) })
      : existing[0];
  return getAdminMessaging(firebaseApp);
}

function parseMinutes(hhmm, fallback) {
  const str = (hhmm || fallback || '').trim();
  const parts = str.split(':').map(Number);
  if (parts.length < 2 || isNaN(parts[0]) || isNaN(parts[1])) return null;
  return parts[0] * 60 + parts[1];
}

function getLocalMinutes(date, timezone = 'Asia/Kolkata') {
  const localStr = new Intl.DateTimeFormat('en-GB', {
    timeZone: timezone,
    hour: '2-digit',
    minute: '2-digit',
    hour12: false
  }).format(new Date(date));
  return parseMinutes(localStr, '00:00');
}

function formatLocalTime(date, timezone = 'Asia/Kolkata') {
  return new Intl.DateTimeFormat('en-US', {
    timeZone: timezone,
    hour: '2-digit',
    minute: '2-digit',
    hour12: true
  }).format(new Date(date));
}

/**
 * Send Firebase push notification to Admins ONLY if check-in or check-out is delayed
 * relative to the configured MonthConfig last punch time.
 */
async function notifyDelayedPunchIfApplicable({ userName, eventType, punchTime }) {
  try {
    const timezone = 'Asia/Kolkata';
    const dateStr = getLocalDateString(new Date(punchTime), timezone);
    const [year, month] = dateStr.split('-').map(Number);

    const monthConfig = await prisma.monthConfig.findUnique({
      where: { year_month: { year, month } }
    });

    const punchMinutes = getLocalMinutes(punchTime, timezone);
    if (punchMinutes === null) return;

    let isDelayed = false;
    let limitStr = '';
    let title = '';

    if (eventType === 'CHECK_IN') {
      limitStr = monthConfig?.arrival_window_end || monthConfig?.punch_time_limit || '10:30';
      const limitMinutes = parseMinutes(limitStr, '10:30');
      if (limitMinutes !== null && punchMinutes > limitMinutes) {
        isDelayed = true;
        title = `Delayed Check-In: ${userName}`;
      }
    } else if (eventType === 'CHECK_OUT') {
      limitStr = monthConfig?.departure_window_end || monthConfig?.work_end_time || '20:00';
      const limitMinutes = parseMinutes(limitStr, '20:00');
      if (limitMinutes !== null && punchMinutes > limitMinutes) {
        isDelayed = true;
        title = `Delayed Check-Out: ${userName}`;
      }
    }

    if (!isDelayed) return;

    const timeFormatted = formatLocalTime(punchTime, timezone);
    const body = `${userName} ${eventType === 'CHECK_IN' ? 'checked in' : 'checked out'} late at ${timeFormatted} (Limit: ${limitStr}).`;

    // Record in-app notifications for admins
    const admins = await prisma.user.findMany({
      where: { role: 'ADMIN' },
      select: { id: true, name: true }
    });
    for (const adm of admins) {
      await prisma.notification.create({
        data: {
          user_id: adm.id,
          user_name: adm.name,
          type: eventType === 'CHECK_IN' ? 'DELAYED_CHECK_IN' : 'DELAYED_CHECK_OUT',
          title,
          message: body,
          target_type: 'ATTENDANCE'
        }
      });
    }

    const messaging = getMessaging();
    if (!messaging) {
      console.log(`[FCM] Skipped push (${title}) — firebase-service-account.json not configured yet.`);
      return;
    }

    const adminIds = admins.map((a) => a.id);
    const tokens = await prisma.fcmToken.findMany({
      where: { user_id: { in: adminIds } },
      select: { token: true }
    });
    if (tokens.length === 0) return;

    const tokenList = tokens.map((t) => t.token);
    const res = await messaging.sendEachForMulticast({
      tokens: tokenList,
      notification: { title, body },
      android: {
        notification: {
          icon: 'ic_stat_notification',
          color: '#0A226B',
          channelId: 'vasp_delayed_punches'
        }
      },
      data: {
        event_type: eventType,
        user_name: userName,
        punch_time: new Date(punchTime).toISOString()
      }
    });
    console.log(`[FCM] Sent delayed punch push: ${res.successCount} ok, ${res.failureCount} failed.`);
  } catch (err) {
    console.warn('[FCM] Error sending delayed punch notification:', err.message);
  }
}

module.exports = {
  notifyDelayedPunchIfApplicable
};
