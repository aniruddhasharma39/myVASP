const jwt = require('jsonwebtoken');
const env = require('../config/env');
const prisma = require('../config/db');
const { sendError } = require('../utils/response');

// In-memory user cache to avoid round-tripping to AWS RDS on every authenticated request (60s TTL)
const userCache = new Map();
const CACHE_TTL_MS = 60 * 1000;

async function authenticate(req, res, next) {
  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return sendError(res, 'Authentication token required.', 401, 'UNAUTHORIZED');
  }

  const token = authHeader.split(' ')[1];
  try {
    const decoded = jwt.verify(token, env.jwtSecret);
    const userId = decoded.id;

    const cached = userCache.get(userId);
    let user = null;

    if (cached && (Date.now() - cached.timestamp < CACHE_TTL_MS)) {
      user = cached.user;
    } else {
      user = await prisma.user.findUnique({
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

      if (user) {
        userCache.set(userId, { user, timestamp: Date.now() });
      }
    }

    if (!user) {
      return sendError(res, 'User no longer exists.', 401, 'UNAUTHORIZED');
    }

    if (user.registration_status === 'REJECTED') {
      return sendError(
        res,
        'Your registration request has been rejected. Please contact the administrator.',
        403,
        'ACCOUNT_REJECTED'
      );
    }

    req.user = user;
    next();
  } catch (err) {
    if (err.name === 'TokenExpiredError') {
      return sendError(res, 'Authentication token has expired.', 401, 'TOKEN_EXPIRED');
    }
    return sendError(res, 'Invalid authentication token.', 401, 'INVALID_TOKEN');
  }
}

function clearUserCache(userId) {
  if (userId) {
    userCache.delete(userId);
  } else {
    userCache.clear();
  }
}

function authorize(...allowedRoles) {
  return (req, res, next) => {
    if (!req.user) {
      return sendError(res, 'Unauthorized.', 401, 'UNAUTHORIZED');
    }
    if (!allowedRoles.includes(req.user.role)) {
      return sendError(res, 'Access denied. You do not have permission to access this resource.', 403, 'FORBIDDEN');
    }
    next();
  };
}

module.exports = {
  authenticate,
  authorize,
  clearUserCache
};
