const authService = require('./auth.service');
const { sendSuccess, sendError } = require('../../utils/response');

async function register(req, res, next) {
  try {
    const { name, email, password } = req.body;

    if (!name || typeof name !== 'string' || name.trim().length === 0) {
      return sendError(res, 'Name is required.', 400, 'VALIDATION_ERROR');
    }
    if (!email || typeof email !== 'string' || !email.includes('@')) {
      return sendError(res, 'A valid email address is required.', 400, 'VALIDATION_ERROR');
    }
    if (!password || typeof password !== 'string' || password.length < 6) {
      return sendError(res, 'Password must be at least 6 characters long.', 400, 'VALIDATION_ERROR');
    }

    const user = await authService.register({
      name: name.trim(),
      email: email.trim().toLowerCase(),
      password
    });

    return sendSuccess(res, user, 201, 'Registration successful. Account is pending approval.');
  } catch (err) {
    next(err);
  }
}

async function login(req, res, next) {
  try {
    const { email, password } = req.body;

    if (!email || !password) {
      return sendError(res, 'Email and password are required.', 400, 'VALIDATION_ERROR');
    }

    const result = await authService.login({
      email: email.trim().toLowerCase(),
      password
    });

    return sendSuccess(res, result, 200, 'Login successful.');
  } catch (err) {
    next(err);
  }
}

module.exports = {
  register,
  login
};

