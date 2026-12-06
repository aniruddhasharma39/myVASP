const MAPPING_TIMEOUT_MS = 2 * 60 * 1000; // 2 minutes

class EnrollmentManager {
  constructor() {
    this.mappings = new Map();
  }

  /**
   * Start a new enrollment session for a user
   */
  startMapping(userId, userName) {
    // If an existing mapping is active, clear its timer
    if (this.mappings.has(userId)) {
      const existing = this.mappings.get(userId);
      if (existing.timer) {
        clearTimeout(existing.timer);
      }
    }

    const timer = setTimeout(() => {
      const current = this.mappings.get(userId);
      if (current && current.status === 'waiting') {
        current.status = 'timed out';
        current.reason = 'Enrollment timed out after 2 minutes';
      }
    }, MAPPING_TIMEOUT_MS);

    const session = {
      userId,
      userName,
      status: 'waiting',
      fingerprintId: null,
      reason: null,
      startedAt: new Date(),
      timer
    };

    this.mappings.set(userId, session);
    return session;
  }

  /**
   * Get current enrollment status for a user
   */
  getStatus(userId) {
    const session = this.mappings.get(userId);
    if (!session) {
      return { status: 'none', message: 'No mapping session active for this user.' };
    }
    return {
      status: session.status,
      fingerprint_id: session.fingerprintId,
      reason: session.reason,
      started_at: session.startedAt
    };
  }

  /**
   * Handle incoming result from MQTT topic attendance/enroll/result
   */
  handleResult(payload) {
    const { status, db_user_id, fingerprint_id, reason } = payload;
    if (!db_user_id) return null;

    const session = this.mappings.get(db_user_id);
    if (!session) {
      // Session might have timed out or not exist, but let's record if known
      return null;
    }

    if (session.timer) {
      clearTimeout(session.timer);
      session.timer = null;
    }

    if (status === 'SUCCESS') {
      session.status = 'success';
      session.fingerprintId = fingerprint_id;
      session.reason = null;
    } else {
      session.status = 'failed';
      session.reason = reason || 'Fingerprint enrollment failed on device';
    }

    return session;
  }
}

const enrollmentManager = new EnrollmentManager();
module.exports = enrollmentManager;

