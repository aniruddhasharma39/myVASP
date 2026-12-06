require('dotenv').config();
const { PrismaClient } = require('@prisma/client');
const bcrypt = require('bcryptjs');

const prisma = new PrismaClient();

async function main() {
  const adminName = process.env.ADMIN_NAME || 'System Administrator';
  const adminEmail = process.env.ADMIN_EMAIL || 'admin@attendance.local';
  const adminPassword = process.env.ADMIN_PASSWORD || 'AdminSecurePassword123!';

  console.log(`Checking for existing admin user (${adminEmail})...`);

  const existingAdmin = await prisma.user.findUnique({
    where: { email: adminEmail }
  });

  if (existingAdmin) {
    console.log(`Admin user already exists with ID: ${existingAdmin.id}`);
    return;
  }

  const salt = await bcrypt.genSalt(10);
  const passwordHash = await bcrypt.hash(adminPassword, salt);

  const admin = await prisma.user.create({
    data: {
      name: adminName,
      email: adminEmail,
      password_hash: passwordHash,
      role: 'ADMIN',
      registration_status: 'ACCEPTED',
      accepted_at: new Date()
    }
  });

  console.log(`Default admin created successfully:`);
  console.log(`  ID: ${admin.id}`);
  console.log(`  Email: ${admin.email}`);
  console.log(`  Role: ${admin.role}`);
}

main()
  .catch((e) => {
    console.error('Error seeding admin:', e);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });

