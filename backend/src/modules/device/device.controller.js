const env = require('../../config/env');
const deviceService = require('./device.service');
const { sendSuccess, sendError } = require('../../utils/response');

async function punch(req, res, next) {
  try {
    // Check device secret key
    const deviceKeyHeader = req.headers['x-device-key'];
    if (!deviceKeyHeader || deviceKeyHeader !== env.deviceKey) {
      return sendError(res, 'Invalid or missing x-device-key header.', 401, 'UNAUTHORIZED_DEVICE');
    }

    const { fingerprint_id, timestamp, sync_status } = req.body;

    if (fingerprint_id === undefined || fingerprint_id === null || isNaN(Number(fingerprint_id))) {
      return sendError(res, 'A numeric fingerprint_id is required.', 400, 'VALIDATION_ERROR');
    }

    if (!timestamp || typeof timestamp !== 'string') {
      return sendError(res, 'A valid ISO 8601 timestamp string is required.', 400, 'VALIDATION_ERROR');
    }

    if (!['LIVE', 'OFFLINE_SYNCED'].includes(sync_status)) {
      return sendError(res, "sync_status must be either 'LIVE' or 'OFFLINE_SYNCED'.", 400, 'VALIDATION_ERROR');
    }

    const result = await deviceService.recordPunch({
      fingerprint_id,
      timestamp,
      sync_status
    });

    return sendSuccess(res, result, 200, 'Punch stored successfully.');
  } catch (err) {
    next(err);
  }
}

async function enrollResult(req, res, next) {
  try {
    const deviceKeyHeader = req.headers['x-device-key'];
    if (!deviceKeyHeader || deviceKeyHeader !== env.deviceKey) {
      return sendError(res, 'Invalid or missing x-device-key header.', 401, 'UNAUTHORIZED_DEVICE');
    }

    const { status, fingerprint_id, db_user_id, reason } = req.body;
    const enrollmentManager = require('../mqtt/enrollment.manager');
    const prisma = require('../../config/db');

    enrollmentManager.handleResult({ status, fingerprint_id, db_user_id, reason });

    if (status === 'SUCCESS' && db_user_id && fingerprint_id !== undefined) {
      const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(db_user_id);
      const user = await prisma.user.findFirst({
        where: isUuid ? { id: db_user_id } : { name: { contains: db_user_id, mode: 'insensitive' } }
      });

      if (user) {
        const fpId = parseInt(fingerprint_id, 10);
        await prisma.user.updateMany({
          where: { fingerprint_id: fpId, NOT: { id: user.id } },
          data: { fingerprint_id: null }
        });

        const updated = await prisma.user.update({
          where: { id: user.id },
          data: { fingerprint_id: fpId }
        });
        console.log(`[Device API] Assigned fingerprint_id ${fpId} to user ${updated.name} (${updated.id})`);
        return sendSuccess(res, updated, 200, `Mapped user ${updated.name} to fingerprint ${fpId}`);
      } else {
        return sendError(res, `No user found matching identifier '${db_user_id}'`, 404, 'NOT_FOUND');
      }
    }

    return sendSuccess(res, { status }, 200, 'Enrollment event processed.');
  } catch (err) {
    next(err);
  }
}

module.exports = {
  punch,
  enrollResult
};

