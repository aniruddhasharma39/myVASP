const express = require('express');
const cors = require('cors');
const authRoutes = require('./modules/auth/auth.routes');
const employeeRoutes = require('./modules/employee/employee.routes');
const adminRoutes = require('./modules/admin/admin.routes');
const deviceRoutes = require('./modules/device/device.routes');
const projectsRoutes = require('./modules/projects/projects.routes');
const workforceRoutes = require('./modules/workforce/workforce.routes');
const procurementRoutes = require('./modules/procurement/procurement.routes');
const reimbursementsRoutes = require('./modules/reimbursements/reimbursements.routes');
const errorHandler = require('./middleware/error');
const { sendSuccess, sendError } = require('./utils/response');

const app = express();

// Middlewares
app.use(cors());
app.use(express.json());

// Health Check
app.get('/api/health', (req, res) => {
  return sendSuccess(res, { status: 'healthy', timestamp: new Date().toISOString() }, 200, 'System is running');
});

// Application Routes
app.use('/api/auth', authRoutes);
app.use('/api/employee', employeeRoutes);
app.use('/api/admin', adminRoutes);
app.use('/api/device', deviceRoutes);
app.use('/api/projects', projectsRoutes);
app.use('/api/workforce', workforceRoutes);
app.use('/api/orders', procurementRoutes);
app.use('/api/reimbursements', reimbursementsRoutes);

// 404 Handler
app.use((req, res) => {
  return sendError(res, `Route not found: ${req.method} ${req.originalUrl}`, 404, 'NOT_FOUND');
});

// Centralized Error Handling Middleware
app.use(errorHandler);

module.exports = app;

