const { sendError } = require('../utils/response');

function errorHandler(err, req, res, next) {
  console.error('Unhandled Error:', err);

  // Prisma unique constraint violation (P2002)
  if (err.code === 'P2002') {
    const target = err.meta?.target ? err.meta.target.join(', ') : 'field';
    return sendError(
      res,
      `A record with this ${target} already exists.`,
      409,
      'CONFLICT'
    );
  }

  // Prisma record not found (P2025)
  if (err.code === 'P2025') {
    return sendError(
      res,
      'The requested record was not found.',
      404,
      'NOT_FOUND'
    );
  }

  // JSON syntax errors in request body
  if (err instanceof SyntaxError && err.status === 400 && 'body' in err) {
    return sendError(res, 'Malformed JSON in request body.', 400, 'INVALID_JSON');
  }

  const statusCode = err.statusCode || 500;
  const message = err.message || 'Internal server error';
  const code = err.code || 'INTERNAL_SERVER_ERROR';

  return sendError(res, message, statusCode, code);
}

module.exports = errorHandler;

