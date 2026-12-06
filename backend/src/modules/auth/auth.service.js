const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const prisma = require('../../config/db');
const env = require('../../config/env');

async function register({ name, email, password }) {
  // Check user limit
  const userCount = await prisma.user.count();
  if (userCount >= env.maxUsers) {
    const error = new Error(`Maximum capacity of ${env.maxUsers} users has been reached. New registrations are refused.`);
    error.statusCode = 403;
    error.code = 'CAPACITY_REACHED';
    throw error;
  }

  // Check if email already exists
  const existingUser = await prisma.user.findUnique({
    where: { email }
  });
  if (existingUser) {
    const error = new Error('A user with this email address already exists.');
    error.statusCode = 409;
    error.code = 'EMAIL_EXISTS';
    throw error;
  }

  const salt = await bcrypt.genSalt(10);
  const passwordHash = await bcrypt.hash(password, salt);

  const user = await prisma.user.create({
    data: {
      name,
      email,
      password_hash: passwordHash,
      role: 'EMPLOYEE',
      registration_status: 'PENDING'
    },
    select: {
      id: true,
      name: true,
      email: true,
      role: true,
      registration_status: true,
      fingerprint_id: true,
      created_at: true
    }
  });

  return user;
}

async function login({ email, password }) {
  const user = await prisma.user.findUnique({
    where: { email }
  });

  if (!user) {
    const error = new Error('Invalid email or password.');
    error.statusCode = 401;
    error.code = 'INVALID_CREDENTIALS';
    throw error;
  }

  const isMatch = await bcrypt.compare(password, user.password_hash);
  if (!isMatch) {
    const error = new Error('Invalid email or password.');
    error.statusCode = 401;
    error.code = 'INVALID_CREDENTIALS';
    throw error;
  }

  // Check if rejected
  if (user.registration_status === 'REJECTED') {
    const error = new Error('Your registration request has been rejected. Please contact the administrator.');
    error.statusCode = 403;
    error.code = 'ACCOUNT_REJECTED';
    throw error;
  }

  // Generate JWT token
  const token = jwt.sign(
    {
      id: user.id,
      email: user.email,
      role: user.role
    },
    env.jwtSecret,
    { expiresIn: env.jwtExpiresIn }
  );

  return {
    token,
    user: {
      id: user.id,
      name: user.name,
      email: user.email,
      role: user.role,
      registration_status: user.registration_status,
      fingerprint_id: user.fingerprint_id,
      accepted_at: user.accepted_at,
      created_at: user.created_at
    }
  };
}

module.exports = {
  register,
  login
};

