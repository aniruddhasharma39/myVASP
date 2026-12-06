const prisma = require('../../config/db');
const { getLocalDateString } = require('../../utils/attendanceCalculator');
const { logAudit, createNotification } = require('../../utils/auditLogger');
const { notifyDelayedPunchIfApplicable } = require('../../utils/fcmSender');

const TIMEZONE = 'Asia/Kolkata';

function createErr(message, statusCode = 400, code = 'BAD_REQUEST') {
  const err = new Error(message);
  err.statusCode = statusCode;
  err.code = code;
  return err;
}

const sessionInclude = {
  contributions: {
    include: {
      project: { select: { id: true, name: true, project_code: true } },
      subProject: { select: { id: true, name: true } },
      module: { select: { id: true, name: true, status: true, progress_percent: true } }
    },
    orderBy: { created_at: 'desc' }
  },
  exceptions: {
    include: {
      reviewedBy: { select: { id: true, name: true } }
    },
    orderBy: { created_at: 'desc' }
  }
};

function enrichSession(session) {
  if (!session) return null;
  const submitted = (session.contributions || []).filter((c) => !c.is_draft);
  const drafts = (session.contributions || []).filter((c) => c.is_draft);
  const approvedException = (session.exceptions || []).find((e) => e.status === 'APPROVED');
  const pendingException = (session.exceptions || []).find((e) => e.status === 'PENDING');
  const endMs = session.check_out_time
    ? new Date(session.check_out_time).getTime()
    : Date.now();
  const elapsedMinutes = Math.max(
    0,
    Math.round((endMs - new Date(session.check_in_time).getTime()) / 60000)
  );

  return {
    ...session,
    submitted_count: submitted.length,
    draft_count: drafts.length,
    has_approved_exception: Boolean(approvedException),
    has_pending_exception: Boolean(pendingException),
    checkout_eligible: submitted.length > 0 || Boolean(approvedException),
    elapsed_minutes: elapsedMinutes
  };
}

async function getTodaySession(userId) {
  const todayStr = getLocalDateString(new Date(), TIMEZONE);
  let session = await prisma.attendanceSession.findUnique({
    where: { user_id_session_date: { user_id: userId, session_date: todayStr } },
    include: sessionInclude
  });

  // Backfill session if employee punched via hardware device today before session existed
  if (!session) {
    const startOfDay = new Date(`${todayStr}T00:00:00.000+05:30`);
    const endOfDay = new Date(`${todayStr}T23:59:59.999+05:30`);
    const firstPunch = await prisma.attendance.findFirst({
      where: {
        user_id: userId,
        punch_time: { gte: startOfDay, lte: endOfDay }
      },
      orderBy: { punch_time: 'asc' }
    });
    if (firstPunch) {
      session = await prisma.attendanceSession.create({
        data: {
          user_id: userId,
          session_date: todayStr,
          check_in_time: firstPunch.punch_time,
          status: 'CHECKED_IN',
          source: 'DEVICE'
        },
        include: sessionInclude
      });
    }
  }

  return {
    date: todayStr,
    session: enrichSession(session)
  };
}

async function checkIn(user, source = 'WEB') {
  const todayStr = getLocalDateString(new Date(), TIMEZONE);
  const existing = await prisma.attendanceSession.findUnique({
    where: { user_id_session_date: { user_id: user.id, session_date: todayStr } },
    include: sessionInclude
  });
  if (existing) {
    return enrichSession(existing);
  }

  const now = new Date();
  const created = await prisma.$transaction(async (tx) => {
    const sess = await tx.attendanceSession.create({
      data: {
        user_id: user.id,
        session_date: todayStr,
        check_in_time: now,
        status: 'CHECKED_IN',
        source
      },
      include: sessionInclude
    });

    await tx.attendance.upsert({
      where: { user_id_punch_time: { user_id: user.id, punch_time: now } },
      update: {},
      create: {
        user_id: user.id,
        punch_time: now,
        sync_status: 'LIVE',
        is_manual: source !== 'DEVICE'
      }
    });

    await logAudit({
      tx,
      action: 'ATTENDANCE_CHECK_IN',
      performedById: user.id,
      entityType: 'ATTENDANCE_SESSION',
      entityId: sess.id,
      updatedValue: { session_date: todayStr, check_in_time: now, source }
    });

    return sess;
  });

  await notifyDelayedPunchIfApplicable({
    userName: user.name || user.email,
    eventType: 'CHECK_IN',
    punchTime: now
  });

  return enrichSession(created);
}

async function checkOut(user) {
  const todayStr = getLocalDateString(new Date(), TIMEZONE);
  const session = await prisma.attendanceSession.findUnique({
    where: { user_id_session_date: { user_id: user.id, session_date: todayStr } },
    include: sessionInclude
  });

  if (!session) {
    throw createErr('No active check-in session found for today.', 400, 'NOT_CHECKED_IN');
  }
  if (session.status === 'CHECKED_OUT') {
    return enrichSession(session);
  }

  const submittedCount = (session.contributions || []).filter((c) => !c.is_draft).length;
  const approvedException = (session.exceptions || []).find((e) => e.status === 'APPROVED');

  const now = new Date();
  if (submittedCount === 0 && !approvedException) {
    // Preserve attempted checkout timestamp even when validation blocks normal checkout
    await prisma.attendanceSession.update({
      where: { id: session.id },
      data: { attempted_checkout_time: now }
    });

    throw createErr(
      'Your daily work contribution is pending. Please update your project activities before completing checkout.',
      400,
      'CONTRIBUTION_REQUIRED'
    );
  }

  const updated = await prisma.$transaction(async (tx) => {
    const sess = await tx.attendanceSession.update({
      where: { id: session.id },
      data: {
        check_out_time: now,
        status: 'CHECKED_OUT'
      },
      include: sessionInclude
    });

    await tx.attendance.upsert({
      where: { user_id_punch_time: { user_id: user.id, punch_time: now } },
      update: {},
      create: {
        user_id: user.id,
        punch_time: now,
        sync_status: 'LIVE',
        is_manual: false
      }
    });

    await logAudit({
      tx,
      action: 'ATTENDANCE_CHECK_OUT',
      performedById: user.id,
      entityType: 'ATTENDANCE_SESSION',
      entityId: sess.id,
      updatedValue: { check_out_time: now, submitted_contributions: submittedCount }
    });

    return sess;
  });

  await notifyDelayedPunchIfApplicable({
    userName: user.name || user.email,
    eventType: 'CHECK_OUT',
    punchTime: now
  });

  return enrichSession(updated);
}

async function getMonthlyAttendanceHistory(userId, year, month) {
  const y = parseInt(year, 10);
  const m = parseInt(month, 10);
  const prefix = `${y}-${String(m).padStart(2, '0')}-`;

  const sessions = await prisma.attendanceSession.findMany({
    where: {
      user_id: userId,
      session_date: { startsWith: prefix }
    },
    include: sessionInclude,
    orderBy: { session_date: 'desc' }
  });

  return sessions.map(enrichSession);
}

async function createOrSubmitContribution(user, data) {
  const todayStr = getLocalDateString(new Date(), TIMEZONE);
  const isDraft = Boolean(data.is_draft);

  if (!data.work_performed?.trim()) {
    throw createErr('Work performed description is required.', 400, 'VALIDATION_ERROR');
  }

  // Ensure an attendance session exists for today (auto-create if employee hasn't checked in yet? No, link if checked in; or auto check-in if needed? Better: require active session or auto-link)
  let session = await prisma.attendanceSession.findUnique({
    where: { user_id_session_date: { user_id: user.id, session_date: todayStr } }
  });
  if (!session) {
    // Allow logging work even before device punch by creating today's session or require check-in;
    // creating WEB session ensures seamless workflow while recording source='WEB'.
    session = await prisma.attendanceSession.create({
      data: {
        user_id: user.id,
        session_date: todayStr,
        check_in_time: new Date(),
        status: 'CHECKED_IN',
        source: 'WEB'
      }
    });
  }

  let mod = null;
  if (data.module_id) {
    mod = await prisma.projectModule.findUnique({
      where: { id: data.module_id },
      include: {
        subProject: { include: { collaborators: true, project: true } }
      }
    });
    if (!mod) throw createErr('Module not found.', 404, 'NOT_FOUND');

    const isAssigned =
      user.role === 'ADMIN' ||
      mod.subProject.primary_assignee_id === user.id ||
      mod.subProject.collaborators.some((c) => c.user_id === user.id);
    if (!isAssigned) {
      throw createErr('You are not authorized to log contributions on this module.', 403, 'FORBIDDEN');
    }
  }

  const prevProgress = mod ? mod.progress_percent : parseInt(data.previous_progress, 10) || 0;
  const updatedProgress =
    data.updated_progress !== undefined
      ? Math.max(0, Math.min(100, parseInt(data.updated_progress, 10) || prevProgress))
      : prevProgress;

  const result = await prisma.$transaction(async (tx) => {
    const contrib = await tx.dailyContribution.create({
      data: {
        user_id: user.id,
        session_id: session.id,
        contribution_date: todayStr,
        project_id: mod ? mod.subProject.project_id : data.project_id || null,
        sub_project_id: mod ? mod.sub_project_id : data.sub_project_id || null,
        module_id: mod ? mod.id : null,
        work_category: data.work_category || (mod ? 'PROJECT_MODULE' : 'ADMIN_WORK'),
        work_performed: data.work_performed.trim(),
        previous_progress: prevProgress,
        updated_progress: updatedProgress,
        time_spent_hours: parseFloat(data.time_spent_hours) || 0.0,
        module_status: data.module_status || mod?.status || null,
        blockers_notes: data.blockers_notes?.trim() || null,
        next_planned_action: data.next_planned_action?.trim() || null,
        attachment_url: data.attachment_url?.trim() || null,
        is_draft: isDraft,
        submitted_at: isDraft ? null : new Date()
      },
      include: {
        project: { select: { id: true, name: true, project_code: true } },
        subProject: { select: { id: true, name: true } },
        module: { select: { id: true, name: true, status: true, progress_percent: true } }
      }
    });

    // Synchronize module progress & status when submitted (not draft)
    if (!isDraft && mod) {
      const modUpdates = {
        progress_percent: updatedProgress
      };
      if (!mod.actual_start_date) {
        modUpdates.actual_start_date = new Date();
      }
      if (data.module_status && data.module_status !== 'COMPLETED') {
        modUpdates.status = data.module_status;
      } else if (mod.status === 'PLANNED' || mod.status === 'NOT_STARTED') {
        modUpdates.status = 'IN_PROGRESS';
      }
      if (data.blockers_notes?.trim()) {
        modUpdates.blocker_reason = data.blockers_notes.trim();
      }

      await tx.projectModule.update({
        where: { id: mod.id },
        data: modUpdates
      });
    }

    if (!isDraft) {
      await logAudit({
        tx,
        action: 'CONTRIBUTION_SUBMITTED',
        performedById: user.id,
        entityType: 'DAILY_CONTRIBUTION',
        entityId: contrib.id,
        previousValue: { progress: prevProgress },
        updatedValue: {
          module_id: mod?.id || null,
          progress: updatedProgress,
          work_category: contrib.work_category
        }
      });
    }

    return contrib;
  });

  return result;
}

async function listContributions(user, { user_id, project_id, date } = {}) {
  const where = {};
  if (user.role !== 'ADMIN') {
    where.user_id = user.id;
  } else if (user_id) {
    where.user_id = user_id;
  }
  if (project_id) where.project_id = project_id;
  if (date) where.contribution_date = date;

  return prisma.dailyContribution.findMany({
    where,
    include: {
      user: { select: { id: true, name: true, email: true } },
      project: { select: { id: true, name: true, project_code: true } },
      subProject: { select: { id: true, name: true } },
      module: { select: { id: true, name: true, status: true, progress_percent: true } }
    },
    orderBy: { created_at: 'desc' },
    take: 150
  });
}

async function createException(user, { exception_type, reason }) {
  if (!exception_type || !reason?.trim()) {
    throw createErr('Exception type and reason are required.', 400, 'VALIDATION_ERROR');
  }
  const todayStr = getLocalDateString(new Date(), TIMEZONE);
  let session = await prisma.attendanceSession.findUnique({
    where: { user_id_session_date: { user_id: user.id, session_date: todayStr } }
  });
  if (!session) {
    session = await prisma.attendanceSession.create({
      data: {
        user_id: user.id,
        session_date: todayStr,
        check_in_time: new Date(),
        status: 'EXCEPTION_PENDING',
        source: 'WEB'
      }
    });
  }

  const exc = await prisma.attendanceException.create({
    data: {
      user_id: user.id,
      session_id: session.id,
      exception_type,
      reason: reason.trim(),
      status: 'PENDING'
    }
  });

  const admins = await prisma.user.findMany({ where: { role: 'ADMIN' } });
  for (const adm of admins) {
    await createNotification({
      userId: adm.id,
      userName: adm.name,
      type: 'ATTENDANCE_EXCEPTION',
      title: `Attendance Exception: ${user.name}`,
      message: `${exception_type}: ${reason.trim()}`,
      targetType: 'ATTENDANCE',
      targetId: exc.id
    });
  }

  return exc;
}

async function listExceptions(user) {
  const where = user.role === 'ADMIN' ? {} : { user_id: user.id };
  return prisma.attendanceException.findMany({
    where,
    include: {
      user: { select: { id: true, name: true, email: true } },
      session: { select: { id: true, session_date: true, check_in_time: true } },
      reviewedBy: { select: { id: true, name: true } }
    },
    orderBy: { created_at: 'desc' }
  });
}

async function reviewException(adminUser, exceptionId, { approved, review_reason }) {
  if (adminUser.role !== 'ADMIN') {
    throw createErr('Administrator permission required.', 403, 'FORBIDDEN');
  }
  if (!review_reason?.trim()) {
    throw createErr('Mandatory review reason is required.', 400, 'VALIDATION_ERROR');
  }

  const existing = await prisma.attendanceException.findUnique({
    where: { id: exceptionId },
    include: { user: true }
  });
  if (!existing) throw createErr('Exception request not found.', 404, 'NOT_FOUND');

  const updated = await prisma.$transaction(async (tx) => {
    const exc = await tx.attendanceException.update({
      where: { id: exceptionId },
      data: {
        status: approved ? 'APPROVED' : 'REJECTED',
        reviewed_by_id: adminUser.id,
        review_reason: review_reason.trim(),
        reviewed_at: new Date()
      }
    });

    await createNotification({
      tx,
      userId: existing.user_id,
      userName: existing.user?.name || 'Employee',
      type: approved ? 'EXCEPTION_APPROVED' : 'EXCEPTION_REJECTED',
      title: `Attendance Exception ${approved ? 'Approved' : 'Rejected'}`,
      message: review_reason.trim(),
      targetType: 'ATTENDANCE',
      targetId: exceptionId
    });

    await logAudit({
      tx,
      action: approved ? 'EXCEPTION_APPROVED' : 'EXCEPTION_REJECTED',
      performedById: adminUser.id,
      entityType: 'ATTENDANCE_EXCEPTION',
      entityId: exceptionId,
      previousValue: { status: existing.status },
      updatedValue: { status: exc.status },
      reason: review_reason.trim()
    });

    return exc;
  });

  return updated;
}

async function getMyNotifications(user) {
  const where = user.role === 'ADMIN' ? {} : { user_id: user.id };
  return prisma.notification.findMany({
    where,
    orderBy: { timestamp: 'desc' },
    take: 50
  });
}

async function markNotificationRead(user, notificationId) {
  const notif = await prisma.notification.findUnique({ where: { id: notificationId } });
  if (!notif) throw createErr('Notification not found.', 404, 'NOT_FOUND');
  if (user.role !== 'ADMIN' && notif.user_id && notif.user_id !== user.id) {
    throw createErr('Forbidden.', 403, 'FORBIDDEN');
  }
  return prisma.notification.update({
    where: { id: notificationId },
    data: { is_read: true }
  });
}

async function registerFcmToken(user, { token, platform = 'android' }) {
  if (!token?.trim()) {
    throw createErr('FCM token is required.', 400, 'VALIDATION_ERROR');
  }
  return prisma.fcmToken.upsert({
    where: { token: token.trim() },
    update: { user_id: user.id, platform },
    create: { user_id: user.id, token: token.trim(), platform }
  });
}

module.exports = {
  getTodaySession,
  checkIn,
  checkOut,
  getMonthlyAttendanceHistory,
  createOrSubmitContribution,
  listContributions,
  createException,
  listExceptions,
  reviewException,
  getMyNotifications,
  markNotificationRead,
  registerFcmToken
};
