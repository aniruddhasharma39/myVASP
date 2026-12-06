const projectsService = require('./projects.service');
const { sendSuccess, sendError } = require('../../utils/response');

async function listProjects(req, res, next) {
  try {
    const includeArchived = req.query.include_archived === 'true';
    const projects = await projectsService.listProjects(req.user, {
      includeArchived,
      status: req.query.status,
      search: req.query.search
    });
    return sendSuccess(res, projects);
  } catch (err) {
    next(err);
  }
}

async function getProjectWorkspace(req, res, next) {
  try {
    const project = await projectsService.getProjectWorkspace(req.user, req.params.id);
    return sendSuccess(res, project);
  } catch (err) {
    next(err);
  }
}

async function createProject(req, res, next) {
  try {
    const project = await projectsService.createProject(req.user, req.body);
    return sendSuccess(res, project, 201, 'Parent project created successfully.');
  } catch (err) {
    if (err.details) {
      return res.status(err.statusCode || 400).json({
        success: false,
        error: { code: err.code, message: err.message, conflicts: err.details }
      });
    }
    next(err);
  }
}

async function archiveProject(req, res, next) {
  try {
    const project = await projectsService.archiveProject(req.user, req.params.id, req.body || {});
    return sendSuccess(res, project, 200, 'Project updated.');
  } catch (err) {
    next(err);
  }
}

async function reviseProjectDeadline(req, res, next) {
  try {
    const project = await projectsService.reviseProjectDeadline(req.user, req.params.id, req.body);
    return sendSuccess(res, project, 200, 'Project deadline revised.');
  } catch (err) {
    if (err.details) {
      return res.status(err.statusCode || 409).json({
        success: false,
        error: { code: err.code, message: err.message, conflicts: err.details }
      });
    }
    next(err);
  }
}

async function createSubProject(req, res, next) {
  try {
    const sub = await projectsService.createSubProject(req.user, req.params.id, req.body);
    return sendSuccess(res, sub, 201, 'Sub-project created and employee notified.');
  } catch (err) {
    next(err);
  }
}

async function reassignSubProject(req, res, next) {
  try {
    const sub = await projectsService.reassignSubProject(req.user, req.params.subId, req.body);
    return sendSuccess(res, sub, 200, 'Sub-project reassigned.');
  } catch (err) {
    next(err);
  }
}

async function reviseSubProjectDeadline(req, res, next) {
  try {
    const sub = await projectsService.reviseSubProjectDeadline(req.user, req.params.subId, req.body);
    return sendSuccess(res, sub, 200, 'Sub-project deadline revised.');
  } catch (err) {
    if (err.details) {
      return res.status(err.statusCode || 409).json({
        success: false,
        error: { code: err.code, message: err.message, conflicts: err.details }
      });
    }
    next(err);
  }
}

async function createModule(req, res, next) {
  try {
    const mod = await projectsService.createModule(req.user, req.params.subId, req.body);
    return sendSuccess(res, mod, 201, 'Module created.');
  } catch (err) {
    next(err);
  }
}

async function updateModule(req, res, next) {
  try {
    const mod = await projectsService.updateModule(req.user, req.params.moduleId, req.body);
    return sendSuccess(res, mod, 200, 'Module updated.');
  } catch (err) {
    next(err);
  }
}

async function submitModuleCompletion(req, res, next) {
  try {
    const mod = await projectsService.submitModuleCompletion(req.user, req.params.moduleId, req.body);
    return sendSuccess(res, mod, 200, 'Module submitted for completion review.');
  } catch (err) {
    next(err);
  }
}

async function reviewModuleCompletion(req, res, next) {
  try {
    const mod = await projectsService.reviewModuleCompletion(req.user, req.params.moduleId, req.body);
    return sendSuccess(res, mod, 200, 'Module review recorded.');
  } catch (err) {
    next(err);
  }
}

async function addModuleDependency(req, res, next) {
  try {
    const dep = await projectsService.addModuleDependency(req.user, req.params.moduleId, req.body);
    return sendSuccess(res, dep, 201, 'Dependency added.');
  } catch (err) {
    next(err);
  }
}

async function deleteModuleDependency(req, res, next) {
  try {
    const result = await projectsService.deleteModuleDependency(req.user, req.params.depId);
    return sendSuccess(res, result, 200, 'Dependency removed.');
  } catch (err) {
    next(err);
  }
}

async function addModuleMilestone(req, res, next) {
  try {
    const ms = await projectsService.addModuleMilestone(req.user, req.params.moduleId, req.body);
    return sendSuccess(res, ms, 201, 'Milestone added.');
  } catch (err) {
    next(err);
  }
}

async function addModuleNote(req, res, next) {
  try {
    const note = await projectsService.addModuleNote(req.user, req.params.moduleId, req.body);
    return sendSuccess(res, note, 201, 'Note added.');
  } catch (err) {
    next(err);
  }
}

async function createExtensionRequest(req, res, next) {
  try {
    const r = await projectsService.createExtensionRequest(req.user, req.body);
    return sendSuccess(res, r, 201, 'Deadline extension request submitted.');
  } catch (err) {
    next(err);
  }
}

async function listExtensionRequests(req, res, next) {
  try {
    const list = await projectsService.listExtensionRequests(req.user);
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function reviewExtensionRequest(req, res, next) {
  try {
    const r = await projectsService.reviewExtensionRequest(req.user, req.params.reqId, req.body);
    return sendSuccess(res, r, 200, 'Extension request reviewed.');
  } catch (err) {
    next(err);
  }
}

async function getProjectContributions(req, res, next) {
  try {
    const list = await projectsService.getProjectContributions(req.user, req.params.id, req.query);
    return sendSuccess(res, list);
  } catch (err) {
    next(err);
  }
}

async function getAdminDashboardOverview(req, res, next) {
  try {
    if (req.user.role !== 'ADMIN') {
      return sendError(res, 'Administrator permission required.', 403, 'FORBIDDEN');
    }
    const data = await projectsService.getAdminDashboardOverview();
    return sendSuccess(res, data);
  } catch (err) {
    next(err);
  }
}

async function getAuditLogs(req, res, next) {
  try {
    if (req.user.role !== 'ADMIN') {
      return sendError(res, 'Administrator permission required.', 403, 'FORBIDDEN');
    }
    const logs = await projectsService.getAuditLogs(req.query);
    return sendSuccess(res, logs);
  } catch (err) {
    next(err);
  }
}

module.exports = {
  listProjects,
  getProjectWorkspace,
  createProject,
  archiveProject,
  reviseProjectDeadline,
  createSubProject,
  reassignSubProject,
  reviseSubProjectDeadline,
  createModule,
  updateModule,
  submitModuleCompletion,
  reviewModuleCompletion,
  addModuleDependency,
  deleteModuleDependency,
  addModuleMilestone,
  addModuleNote,
  createExtensionRequest,
  listExtensionRequests,
  reviewExtensionRequest,
  getProjectContributions,
  getAdminDashboardOverview,
  getAuditLogs
};
