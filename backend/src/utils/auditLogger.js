const prisma = require('../config/db');

async function logAudit({
  tx = prisma,
  action,
  performedById = null,
  entityType,
  entityId,
  previousValue = null,
  updatedValue = null,
  reason = null
}) {
  try {
    await tx.auditLog.create({
      data: {
        action,
        performed_by_id: performedById,
        entity_type: entityType,
        entity_id: String(entityId),
        previous_value: previousValue,
        updated_value: updatedValue,
        reason
      }
    });
  } catch (err) {
    console.warn('[AuditLog] Failed to write audit entry:', err.message);
  }
}

async function createNotification({
  tx = prisma,
  userId = null,
  userName = 'System',
  type,
  title = null,
  message,
  targetType = null,
  targetId = null
}) {
  try {
    await tx.notification.create({
      data: {
        user_id: userId,
        user_name: userName,
        type,
        title,
        message,
        target_type: targetType,
        target_id: targetId ? String(targetId) : null
      }
    });
  } catch (err) {
    console.warn('[Notification] Failed to create notification:', err.message);
  }
}

module.exports = {
  logAudit,
  createNotification
};
