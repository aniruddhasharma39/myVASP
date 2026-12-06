const { PrismaClient } = require('@prisma/client');

// Optimize Prisma logging: Only log errors to keep terminal clean and avoid console overhead
const prisma = new PrismaClient({
  log: ['error']
});

module.exports = prisma;
