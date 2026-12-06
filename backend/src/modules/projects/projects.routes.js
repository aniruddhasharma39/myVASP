const express = require('express');
const projectsController = require('./projects.controller');
const { authenticate, authorize } = require('../../middleware/auth');

const router = express.Router();

// All project routes require authentication; fine-grained RBAC is enforced in controller/service
router.use(authenticate);

// Admin Executive Overview & Audit Logs
router.get('/dashboard/overview', authorize('ADMIN'), projectsController.getAdminDashboardOverview);
router.get('/audit-logs', authorize('ADMIN'), projectsController.getAuditLogs);

// Deadline Extension Requests
router.get('/extension-requests', projectsController.listExtensionRequests);
router.post('/extension-requests', projectsController.createExtensionRequest);
router.patch('/extension-requests/:reqId/review', authorize('ADMIN'), projectsController.reviewExtensionRequest);

// Parent Projects
router.get('/', projectsController.listProjects);
router.post('/', authorize('ADMIN'), projectsController.createProject);
router.get('/:id', projectsController.getProjectWorkspace);
router.patch('/:id/archive', authorize('ADMIN'), projectsController.archiveProject);
router.patch('/:id/deadline', authorize('ADMIN'), projectsController.reviseProjectDeadline);
router.get('/:id/contributions', projectsController.getProjectContributions);

// Sub-Projects
router.post('/:id/sub-projects', authorize('ADMIN'), projectsController.createSubProject);
router.patch('/sub-projects/:subId/reassign', authorize('ADMIN'), projectsController.reassignSubProject);
router.patch('/sub-projects/:subId/deadline', authorize('ADMIN'), projectsController.reviseSubProjectDeadline);

// Modules (Employee-driven within assigned sub-project, or Admin)
router.post('/sub-projects/:subId/modules', projectsController.createModule);
router.patch('/modules/:moduleId', projectsController.updateModule);
router.post('/modules/:moduleId/submit-completion', projectsController.submitModuleCompletion);
router.patch('/modules/:moduleId/review', authorize('ADMIN'), projectsController.reviewModuleCompletion);

// Dependencies, Milestones & Timeline Notes
router.post('/modules/:moduleId/dependencies', projectsController.addModuleDependency);
router.delete('/dependencies/:depId', projectsController.deleteModuleDependency);
router.post('/modules/:moduleId/milestones', projectsController.addModuleMilestone);
router.post('/modules/:moduleId/notes', projectsController.addModuleNote);

module.exports = router;
