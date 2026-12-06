const prisma = require('../../config/db');
const { logAudit, createNotification } = require('../../utils/auditLogger');
const {
  enrichProject,
  enrichSubProject,
  enrichModule,
  createsDependencyCycle
} = require('../../utils/projectHealth');

const MODULE_STATUSES = [
  'NOT_STARTED',
  'PLANNED',
  'IN_PROGRESS',
  'ON_HOLD',
  'BLOCKED',
  'UNDER_REVIEW',
  'COMPLETED',
  'CANCELLED'
];
const PRIORITIES = ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL'];
const DEP_TYPES = ['FS', 'SS', 'FF', 'SF'];

function createErr(message, statusCode = 400, code = 'BAD_REQUEST', extra = null) {
  const err = new Error(message);
  err.statusCode = statusCode;
  err.code = code;
  if (extra) err.details = extra;
  return err;
}

const fullProjectInclude = {
  createdBy: { select: { id: true, name: true, email: true } },
  deadlineRevisions: {
    include: { revisedBy: { select: { id: true, name: true } } },
    orderBy: { created_at: 'desc' }
  },
  subProjects: {
    include: {
      primaryAssignee: { select: { id: true, name: true, email: true, role: true } },
      collaborators: {
        include: { user: { select: { id: true, name: true, email: true } } }
      },
      deadlineRevisions: {
        include: { revisedBy: { select: { id: true, name: true } } },
        orderBy: { created_at: 'desc' }
      },
      modules: {
        include: {
          assignedTo: { select: { id: true, name: true, email: true } },
          dependenciesAsDependent: {
            include: {
              sourceModule: { select: { id: true, name: true, planned_end_date: true, status: true } }
            }
          },
          dependenciesAsSource: {
            include: {
              dependentModule: { select: { id: true, name: true, planned_start_date: true, status: true } }
            }
          },
          milestones: { orderBy: { target_date: 'asc' } },
          notes: { orderBy: { created_at: 'desc' } },
          scheduleRevisions: { orderBy: { created_at: 'desc' } }
        },
        orderBy: [{ planned_start_date: 'asc' }, { created_at: 'asc' }]
      }
    },
    orderBy: { created_at: 'asc' }
  }
};

function isUserAssignedToSubProject(sub, userId) {
  if (!sub || !userId) return false;
  if (sub.primary_assignee_id === userId) return true;
  return (sub.collaborators || []).some((c) => c.user_id === userId);
}

function assertAdmin(user) {
  if (!user || user.role !== 'ADMIN') {
    throw createErr('Administrator permission required.', 403, 'FORBIDDEN');
  }
}

async function generateProjectCode(tx = prisma) {
  const count = await tx.project.count();
  return `VASP-PRJ-${String(count + 1).padStart(4, '0')}`;
}

/**
 * List parent projects.
 * Admin sees all projects; Employee sees only projects where they are assigned to >=1 sub-project.
 */
async function listProjects(user, { includeArchived = false, status, search } = {}) {
  const where = {};
  if (!includeArchived) where.is_archived = false;
  if (status && status !== 'ALL') where.status = status;

  if (user.role !== 'ADMIN') {
    where.subProjects = {
      some: {
        is_archived: false,
        OR: [
          { primary_assignee_id: user.id },
          { collaborators: { some: { user_id: user.id } } }
        ]
      }
    };
  }

  const projects = await prisma.project.findMany({
    where,
    include: fullProjectInclude,
    orderBy: { updated_at: 'desc' }
  });

  let enriched = projects.map((p) => {
    const ep = enrichProject(p);
    if (user.role !== 'ADMIN') {
      // Filter sub-projects to only those assigned to this employee
      ep.subProjects = ep.subProjects.filter(
        (s) => !s.is_archived && isUserAssignedToSubProject(s, user.id)
      );
    }
    return ep;
  });

  if (search && search.trim()) {
    const q = search.trim().toLowerCase();
    enriched = enriched.filter(
      (p) =>
        p.name.toLowerCase().includes(q) ||
        p.client_name.toLowerCase().includes(q) ||
        p.project_code.toLowerCase().includes(q)
    );
  }

  return enriched;
}

async function getProjectWorkspace(user, projectId) {
  const project = await prisma.project.findUnique({
    where: { id: projectId },
    include: fullProjectInclude
  });
  if (!project) throw createErr('Project not found.', 404, 'NOT_FOUND');

  if (user.role !== 'ADMIN') {
    const hasAccess = project.subProjects.some(
      (s) => !s.is_archived && isUserAssignedToSubProject(s, user.id)
    );
    if (!hasAccess) {
      throw createErr('You are not authorized to access this project.', 403, 'FORBIDDEN');
    }
  }

  const enriched = enrichProject(project);
  if (user.role !== 'ADMIN') {
    enriched.subProjects = enriched.subProjects.filter(
      (s) => !s.is_archived && isUserAssignedToSubProject(s, user.id)
    );
  }
  return enriched;
}

/**
 * Parent Project Creation (4 mandatory fields: name, client_name, description, due_date)
 */
async function createProject(adminUser, { name, client_name, description, due_date }) {
  assertAdmin(adminUser);
  if (!name?.trim() || !client_name?.trim() || !description?.trim() || !due_date) {
    throw createErr(
      'Project Name, Client, Description, and Due Date are all required.',
      400,
      'VALIDATION_ERROR'
    );
  }

  const deadline = new Date(due_date);
  if (isNaN(deadline.getTime())) {
    throw createErr('Invalid due date.', 400, 'VALIDATION_ERROR');
  }

  const created = await prisma.$transaction(async (tx) => {
    const code = await generateProjectCode(tx);
    const project = await tx.project.create({
      data: {
        project_code: code,
        name: name.trim(),
        client_name: client_name.trim(),
        description: description.trim(),
        status: 'NOT_STARTED',
        original_deadline: deadline,
        current_deadline: deadline,
        created_by_id: adminUser.id
      },
      include: fullProjectInclude
    });

    await logAudit({
      tx,
      action: 'PROJECT_CREATED',
      performedById: adminUser.id,
      entityType: 'PROJECT',
      entityId: project.id,
      updatedValue: {
        project_code: project.project_code,
        name: project.name,
        client_name: project.client_name,
        deadline: project.current_deadline
      }
    });

    return project;
  });

  return enrichProject(created);
}

async function archiveProject(adminUser, projectId, { is_archived = true, status } = {}) {
  assertAdmin(adminUser);
  const existing = await prisma.project.findUnique({ where: { id: projectId } });
  if (!existing) throw createErr('Project not found.', 404, 'NOT_FOUND');

  const updated = await prisma.project.update({
    where: { id: projectId },
    data: {
      is_archived,
      status: status || (is_archived ? 'ARCHIVED' : existing.status),
      actual_completion_date: status === 'COMPLETED' ? new Date() : existing.actual_completion_date
    },
    include: fullProjectInclude
  });

  await logAudit({
    action: is_archived ? 'PROJECT_ARCHIVED' : 'PROJECT_UPDATED',
    performedById: adminUser.id,
    entityType: 'PROJECT',
    entityId: projectId,
    previousValue: { status: existing.status, is_archived: existing.is_archived },
    updatedValue: { status: updated.status, is_archived: updated.is_archived }
  });

  return enrichProject(updated);
}

/**
 * Revise Parent Project Deadline (Admin only, mandatory reason, conflict check on shorten)
 */
async function reviseProjectDeadline(adminUser, projectId, { revised_deadline, reason }) {
  assertAdmin(adminUser);
  if (!revised_deadline || !reason?.trim()) {
    throw createErr('Revised deadline and mandatory reason are required.', 400, 'VALIDATION_ERROR');
  }

  const newDeadline = new Date(revised_deadline);
  if (isNaN(newDeadline.getTime())) {
    throw createErr('Invalid revised deadline.', 400, 'VALIDATION_ERROR');
  }

  const project = await prisma.project.findUnique({
    where: { id: projectId },
    include: {
      subProjects: {
        where: { is_archived: false },
        include: { modules: true }
      }
    }
  });
  if (!project) throw createErr('Project not found.', 404, 'NOT_FOUND');

  // If shortening deadline, check for sub-project & module conflicts
  const conflicts = [];
  if (newDeadline.getTime() < new Date(project.current_deadline).getTime()) {
    for (const sub of project.subProjects) {
      if (new Date(sub.current_deadline).getTime() > newDeadline.getTime()) {
        conflicts.push({
          type: 'SUB_PROJECT',
          id: sub.id,
          name: sub.name,
          current_deadline: sub.current_deadline
        });
      }
      for (const mod of sub.modules) {
        if (
          mod.status !== 'COMPLETED' &&
          mod.status !== 'CANCELLED' &&
          new Date(mod.planned_end_date).getTime() > newDeadline.getTime()
        ) {
          conflicts.push({
            type: 'MODULE',
            id: mod.id,
            name: `${sub.name} / ${mod.name}`,
            current_deadline: mod.planned_end_date
          });
        }
      }
    }
  }

  if (conflicts.length > 0) {
    throw createErr(
      `Cannot shorten parent deadline: ${conflicts.length} sub-project(s)/module(s) exceed the new date.`,
      409,
      'DEADLINE_CONFLICT',
      conflicts
    );
  }

  const prev = new Date(project.current_deadline);
  const extDays = Math.round((newDeadline.getTime() - prev.getTime()) / (1000 * 60 * 60 * 24));

  const updated = await prisma.$transaction(async (tx) => {
    await tx.deadlineRevision.create({
      data: {
        entity_type: 'PROJECT',
        project_id: projectId,
        previous_deadline: prev,
        revised_deadline: newDeadline,
        extension_days: extDays,
        reason: reason.trim(),
        revised_by_id: adminUser.id
      }
    });

    const p = await tx.project.update({
      where: { id: projectId },
      data: { current_deadline: newDeadline },
      include: fullProjectInclude
    });

    await logAudit({
      tx,
      action: 'PROJECT_DEADLINE_REVISED',
      performedById: adminUser.id,
      entityType: 'PROJECT',
      entityId: projectId,
      previousValue: { current_deadline: prev },
      updatedValue: { current_deadline: newDeadline, extension_days: extDays },
      reason: reason.trim()
    });

    return p;
  });

  return enrichProject(updated);
}

/**
 * Create Sub-Project (Admin only, deadline <= parent current_deadline)
 */
async function createSubProject(
  adminUser,
  projectId,
  { name, description, due_date, primary_assignee_id, collaborator_ids = [] }
) {
  assertAdmin(adminUser);
  if (!name?.trim() || !due_date || !primary_assignee_id) {
    throw createErr(
      'Sub-project name, due date, and primary assigned employee are required.',
      400,
      'VALIDATION_ERROR'
    );
  }

  const parent = await prisma.project.findUnique({ where: { id: projectId } });
  if (!parent) throw createErr('Parent project not found.', 404, 'NOT_FOUND');

  const deadline = new Date(due_date);
  if (isNaN(deadline.getTime())) {
    throw createErr('Invalid sub-project due date.', 400, 'VALIDATION_ERROR');
  }

  if (deadline.getTime() > new Date(parent.current_deadline).getTime()) {
    throw createErr(
      'Sub-project deadline must be earlier than or equal to the parent project deadline.',
      400,
      'DEADLINE_EXCEEDS_PARENT'
    );
  }

  const assignee = await prisma.user.findUnique({ where: { id: primary_assignee_id } });
  if (!assignee) throw createErr('Assigned employee not found.', 404, 'NOT_FOUND');

  const collabIds = Array.isArray(collaborator_ids)
    ? [...new Set(collaborator_ids.filter((id) => id && id !== primary_assignee_id))]
    : [];

  const sub = await prisma.$transaction(async (tx) => {
    const created = await tx.subProject.create({
      data: {
        project_id: projectId,
        name: name.trim(),
        description: description?.trim() || null,
        primary_assignee_id,
        status: 'NOT_STARTED',
        original_deadline: deadline,
        current_deadline: deadline,
        created_by_id: adminUser.id,
        collaborators: collabIds.length
          ? { create: collabIds.map((uid) => ({ user_id: uid, role: 'COLLABORATOR' })) }
          : undefined
      },
      include: fullProjectInclude.subProjects.include
    });

    if (parent.status === 'NOT_STARTED') {
      await tx.project.update({
        where: { id: projectId },
        data: { status: 'IN_PROGRESS' }
      });
    }

    await createNotification({
      tx,
      userId: assignee.id,
      userName: assignee.name,
      type: 'SUB_PROJECT_ASSIGNED',
      title: `Assigned to ${created.name}`,
      message: `Parent: ${parent.name} | Sub-Project: ${created.name} | Due: ${deadline.toISOString().slice(0, 10)}${description ? ` | ${description.trim()}` : ''}`,
      targetType: 'PROJECT',
      targetId: projectId
    });

    await logAudit({
      tx,
      action: 'SUB_PROJECT_CREATED',
      performedById: adminUser.id,
      entityType: 'SUB_PROJECT',
      entityId: created.id,
      updatedValue: {
        project_id: projectId,
        name: created.name,
        primary_assignee_id,
        deadline
      }
    });

    return created;
  });

  return enrichSubProject(sub);
}

async function reassignSubProject(
  adminUser,
  subProjectId,
  { primary_assignee_id, collaborator_ids = [], reason }
) {
  assertAdmin(adminUser);
  if (!primary_assignee_id) {
    throw createErr('Primary assigned employee is required.', 400, 'VALIDATION_ERROR');
  }

  const existing = await prisma.subProject.findUnique({
    where: { id: subProjectId },
    include: { project: true, primaryAssignee: true }
  });
  if (!existing) throw createErr('Sub-project not found.', 404, 'NOT_FOUND');

  const newAssignee = await prisma.user.findUnique({ where: { id: primary_assignee_id } });
  if (!newAssignee) throw createErr('Employee not found.', 404, 'NOT_FOUND');

  const collabIds = Array.isArray(collaborator_ids)
    ? [...new Set(collaborator_ids.filter((id) => id && id !== primary_assignee_id))]
    : [];

  const updated = await prisma.$transaction(async (tx) => {
    await tx.subProjectCollaborator.deleteMany({ where: { sub_project_id: subProjectId } });
    if (collabIds.length > 0) {
      await tx.subProjectCollaborator.createMany({
        data: collabIds.map((uid) => ({ sub_project_id: subProjectId, user_id: uid })),
        skipDuplicates: true
      });
    }

    const sub = await tx.subProject.update({
      where: { id: subProjectId },
      data: { primary_assignee_id },
      include: fullProjectInclude.subProjects.include
    });

    await createNotification({
      tx,
      userId: newAssignee.id,
      userName: newAssignee.name,
      type: 'SUB_PROJECT_REASSIGNED',
      title: `Assigned to ${sub.name}`,
      message: `You are now primary owner of ${sub.name} under ${existing.project.name} (Due: ${new Date(sub.current_deadline).toISOString().slice(0, 10)}).`,
      targetType: 'PROJECT',
      targetId: existing.project_id
    });

    await logAudit({
      tx,
      action: 'EMPLOYEE_REASSIGNED',
      performedById: adminUser.id,
      entityType: 'SUB_PROJECT',
      entityId: subProjectId,
      previousValue: { primary_assignee_id: existing.primary_assignee_id },
      updatedValue: { primary_assignee_id, collaborator_ids: collabIds },
      reason: reason?.trim() || 'Administrative reassignment'
    });

    return sub;
  });

  return enrichSubProject(updated);
}

async function reviseSubProjectDeadline(adminUser, subProjectId, { revised_deadline, reason }) {
  assertAdmin(adminUser);
  if (!revised_deadline || !reason?.trim()) {
    throw createErr('Revised deadline and reason are required.', 400, 'VALIDATION_ERROR');
  }

  const newDeadline = new Date(revised_deadline);
  if (isNaN(newDeadline.getTime())) {
    throw createErr('Invalid deadline.', 400, 'VALIDATION_ERROR');
  }

  const sub = await prisma.subProject.findUnique({
    where: { id: subProjectId },
    include: { project: true, modules: true, primaryAssignee: true }
  });
  if (!sub) throw createErr('Sub-project not found.', 404, 'NOT_FOUND');

  if (newDeadline.getTime() > new Date(sub.project.current_deadline).getTime()) {
    throw createErr(
      'Sub-project deadline cannot exceed the parent project deadline.',
      400,
      'DEADLINE_EXCEEDS_PARENT'
    );
  }

  const conflicts = [];
  if (newDeadline.getTime() < new Date(sub.current_deadline).getTime()) {
    for (const mod of sub.modules) {
      if (
        mod.status !== 'COMPLETED' &&
        mod.status !== 'CANCELLED' &&
        new Date(mod.planned_end_date).getTime() > newDeadline.getTime()
      ) {
        conflicts.push({
          type: 'MODULE',
          id: mod.id,
          name: mod.name,
          current_deadline: mod.planned_end_date
        });
      }
    }
  }
  if (conflicts.length > 0) {
    throw createErr(
      `Cannot shorten sub-project deadline: ${conflicts.length} module(s) exceed the new date.`,
      409,
      'DEADLINE_CONFLICT',
      conflicts
    );
  }

  const prev = new Date(sub.current_deadline);
  const extDays = Math.round((newDeadline.getTime() - prev.getTime()) / (1000 * 60 * 60 * 24));

  const updated = await prisma.$transaction(async (tx) => {
    await tx.deadlineRevision.create({
      data: {
        entity_type: 'SUB_PROJECT',
        project_id: sub.project_id,
        sub_project_id: subProjectId,
        previous_deadline: prev,
        revised_deadline: newDeadline,
        extension_days: extDays,
        reason: reason.trim(),
        revised_by_id: adminUser.id
      }
    });

    const updatedSub = await tx.subProject.update({
      where: { id: subProjectId },
      data: { current_deadline: newDeadline },
      include: fullProjectInclude.subProjects.include
    });

    await createNotification({
      tx,
      userId: sub.primary_assignee_id,
      userName: sub.primaryAssignee?.name || 'Employee',
      type: 'DEADLINE_REVISED',
      title: `Deadline Updated: ${sub.name}`,
      message: `New deadline: ${newDeadline.toISOString().slice(0, 10)} (${extDays >= 0 ? `+${extDays}` : extDays}d). Reason: ${reason.trim()}`,
      targetType: 'PROJECT',
      targetId: sub.project_id
    });

    await logAudit({
      tx,
      action: 'SUB_PROJECT_DEADLINE_REVISED',
      performedById: adminUser.id,
      entityType: 'SUB_PROJECT',
      entityId: subProjectId,
      previousValue: { current_deadline: prev },
      updatedValue: { current_deadline: newDeadline, extension_days: extDays },
      reason: reason.trim()
    });

    return updatedSub;
  });

  return enrichSubProject(updated);
}

/**
 * Employee-driven Module Planning inside assigned Sub-Project
 */
async function createModule(user, subProjectId, data) {
  const sub = await prisma.subProject.findUnique({
    where: { id: subProjectId },
    include: { project: true, collaborators: true }
  });
  if (!sub) throw createErr('Sub-project not found.', 404, 'NOT_FOUND');

  if (user.role !== 'ADMIN' && !isUserAssignedToSubProject(sub, user.id)) {
    throw createErr('You are not assigned to this sub-project.', 403, 'FORBIDDEN');
  }

  if (!data.name?.trim() || !data.planned_start_date || !data.planned_end_date) {
    throw createErr(
      'Module name, planned start date, and planned end date are required.',
      400,
      'VALIDATION_ERROR'
    );
  }

  const start = new Date(data.planned_start_date);
  const end = new Date(data.planned_end_date);
  if (isNaN(start.getTime()) || isNaN(end.getTime()) || end < start) {
    throw createErr('Invalid module start/end dates.', 400, 'VALIDATION_ERROR');
  }

  if (end.getTime() > new Date(sub.current_deadline).getTime()) {
    throw createErr(
      'Module planned end date cannot exceed the sub-project deadline.',
      400,
      'DEADLINE_EXCEEDS_SUBPROJECT'
    );
  }

  if (user.role !== 'ADMIN') {
    const scopeStart = new Date(sub.created_at);
    scopeStart.setUTCHours(0, 0, 0, 0);
    if (start.getTime() < scopeStart.getTime() - 24 * 60 * 60 * 1000) {
      throw createErr(
        'Module cannot be scheduled before the sub-project creation date without admin permission.',
        400,
        'INVALID_START_DATE'
      );
    }
  }

  const mod = await prisma.$transaction(async (tx) => {
    const created = await tx.projectModule.create({
      data: {
        sub_project_id: subProjectId,
        name: data.name.trim(),
        description: data.description?.trim() || null,
        objectives: data.objectives?.trim() || null,
        expected_deliverables: data.expected_deliverables?.trim() || null,
        acceptance_criteria: data.acceptance_criteria?.trim() || null,
        priority: PRIORITIES.includes(data.priority) ? data.priority : 'MEDIUM',
        estimated_effort_hours: parseFloat(data.estimated_effort_hours) || 8.0,
        baseline_start_date: start,
        baseline_end_date: end,
        planned_start_date: start,
        planned_end_date: end,
        status: 'PLANNED',
        is_milestone: Boolean(data.is_milestone),
        is_important_deliverable: Boolean(data.is_important_deliverable),
        assigned_to_id: data.assigned_to_id || sub.primary_assignee_id,
        created_by_id: user.id
      },
      include: fullProjectInclude.subProjects.include.modules.include
    });

    if (sub.status === 'NOT_STARTED') {
      await tx.subProject.update({
        where: { id: subProjectId },
        data: { status: 'IN_PROGRESS' }
      });
    }

    await logAudit({
      tx,
      action: 'MODULE_CREATED',
      performedById: user.id,
      entityType: 'MODULE',
      entityId: created.id,
      updatedValue: {
        sub_project_id: subProjectId,
        name: created.name,
        planned_start_date: start,
        planned_end_date: end
      }
    });

    return created;
  });

  return enrichModule(mod);
}

async function updateModule(user, moduleId, data) {
  const existing = await prisma.projectModule.findUnique({
    where: { id: moduleId },
    include: {
      subProject: { include: { collaborators: true, project: true } }
    }
  });
  if (!existing) throw createErr('Module not found.', 404, 'NOT_FOUND');

  if (user.role !== 'ADMIN' && !isUserAssignedToSubProject(existing.subProject, user.id)) {
    throw createErr('You are not authorized to modify this module.', 403, 'FORBIDDEN');
  }

  const updateData = {};
  if (data.name !== undefined) updateData.name = data.name.trim();
  if (data.description !== undefined) updateData.description = data.description?.trim() || null;
  if (data.objectives !== undefined) updateData.objectives = data.objectives?.trim() || null;
  if (data.expected_deliverables !== undefined) {
    updateData.expected_deliverables = data.expected_deliverables?.trim() || null;
  }
  if (data.acceptance_criteria !== undefined) {
    updateData.acceptance_criteria = data.acceptance_criteria?.trim() || null;
  }
  if (data.priority && PRIORITIES.includes(data.priority)) updateData.priority = data.priority;
  if (data.estimated_effort_hours !== undefined) {
    updateData.estimated_effort_hours = parseFloat(data.estimated_effort_hours) || 8.0;
  }
  if (data.is_milestone !== undefined) updateData.is_milestone = Boolean(data.is_milestone);
  if (data.is_important_deliverable !== undefined) {
    updateData.is_important_deliverable = Boolean(data.is_important_deliverable);
  }
  if (data.progress_percent !== undefined) {
    updateData.progress_percent = Math.max(0, Math.min(100, parseInt(data.progress_percent, 10) || 0));
  }

  // Validate status & blocker requirements
  if (data.status && MODULE_STATUSES.includes(data.status)) {
    if (data.status === 'COMPLETED' && user.role !== 'ADMIN') {
      throw createErr(
        'Employees must submit modules for completion review rather than marking them Completed directly.',
        403,
        'REVIEW_REQUIRED'
      );
    }
    if (data.status === 'BLOCKED' || data.status === 'ON_HOLD') {
      if (!data.blocker_reason?.trim() && !existing.blocker_reason) {
        throw createErr(
          'A blocker/hold reason is required when marking a module Blocked or On Hold.',
          400,
          'VALIDATION_ERROR'
        );
      }
      updateData.blocker_reason = data.blocker_reason?.trim() || existing.blocker_reason;
      updateData.blocker_impact = data.blocker_impact?.trim() || existing.blocker_impact;
      if (data.blocker_resolution_date !== undefined) {
        updateData.blocker_resolution_date = data.blocker_resolution_date
          ? new Date(data.blocker_resolution_date)
          : null;
      }
    }
    updateData.status = data.status;
    if (data.status === 'IN_PROGRESS' && !existing.actual_start_date) {
      updateData.actual_start_date = new Date();
    }
    if (data.status === 'COMPLETED') {
      updateData.actual_completion_date = new Date();
      updateData.progress_percent = 100;
    }
  }

  // Schedule adjustment (never overwrites baseline_start_date / baseline_end_date)
  const newStart = data.planned_start_date ? new Date(data.planned_start_date) : existing.planned_start_date;
  const newEnd = data.planned_end_date ? new Date(data.planned_end_date) : existing.planned_end_date;
  const datesChanged =
    newStart.getTime() !== new Date(existing.planned_start_date).getTime() ||
    newEnd.getTime() !== new Date(existing.planned_end_date).getTime();

  if (datesChanged) {
    if (newEnd < newStart) {
      throw createErr('Planned end date cannot precede start date.', 400, 'VALIDATION_ERROR');
    }
    if (newEnd.getTime() > new Date(existing.subProject.current_deadline).getTime()) {
      throw createErr(
        'Module planned end date cannot exceed the sub-project deadline.',
        400,
        'DEADLINE_EXCEEDS_SUBPROJECT'
      );
    }
    updateData.planned_start_date = newStart;
    updateData.planned_end_date = newEnd;
  }

  const updated = await prisma.$transaction(async (tx) => {
    if (datesChanged) {
      await tx.moduleScheduleRevision.create({
        data: {
          module_id: moduleId,
          previous_start: existing.planned_start_date,
          previous_end: existing.planned_end_date,
          new_start: newStart,
          new_end: newEnd,
          reason: data.schedule_reason?.trim() || 'Schedule adjusted',
          changed_by_name: user.name || user.email
        }
      });
    }

    const m = await tx.projectModule.update({
      where: { id: moduleId },
      data: updateData,
      include: fullProjectInclude.subProjects.include.modules.include
    });

    if (updateData.status === 'BLOCKED') {
      const admins = await tx.user.findMany({ where: { role: 'ADMIN' } });
      for (const adm of admins) {
        await createNotification({
          tx,
          userId: adm.id,
          userName: adm.name,
          type: 'MODULE_BLOCKED',
          title: `Module Blocked: ${m.name}`,
          message: `Reported by ${user.name}. Reason: ${updateData.blocker_reason}`,
          targetType: 'PROJECT',
          targetId: existing.subProject.project_id
        });
      }
    }

    await logAudit({
      tx,
      action: 'MODULE_UPDATED',
      performedById: user.id,
      entityType: 'MODULE',
      entityId: moduleId,
      previousValue: {
        status: existing.status,
        progress_percent: existing.progress_percent,
        planned_end_date: existing.planned_end_date
      },
      updatedValue: updateData,
      reason: data.schedule_reason?.trim() || updateData.blocker_reason || null
    });

    return m;
  });

  return enrichModule(updated);
}

async function submitModuleCompletion(
  user,
  moduleId,
  { completion_summary, final_deliverables, pending_observations }
) {
  const existing = await prisma.projectModule.findUnique({
    where: { id: moduleId },
    include: { subProject: { include: { collaborators: true, project: true } } }
  });
  if (!existing) throw createErr('Module not found.', 404, 'NOT_FOUND');

  if (user.role !== 'ADMIN' && !isUserAssignedToSubProject(existing.subProject, user.id)) {
    throw createErr('Forbidden.', 403, 'FORBIDDEN');
  }

  if (!completion_summary?.trim()) {
    throw createErr('Completion summary is required.', 400, 'VALIDATION_ERROR');
  }

  const updated = await prisma.$transaction(async (tx) => {
    const m = await tx.projectModule.update({
      where: { id: moduleId },
      data: {
        status: 'UNDER_REVIEW',
        progress_percent: 100,
        completion_summary: completion_summary.trim(),
        final_deliverables: final_deliverables?.trim() || null,
        pending_observations: pending_observations?.trim() || null
      },
      include: fullProjectInclude.subProjects.include.modules.include
    });

    const admins = await tx.user.findMany({ where: { role: 'ADMIN' } });
    for (const adm of admins) {
      await createNotification({
        tx,
        userId: adm.id,
        userName: adm.name,
        type: 'COMPLETION_REVIEW',
        title: `Review Requested: ${m.name}`,
        message: `${user.name} submitted ${m.name} (${existing.subProject.project.name}) for completion review.`,
        targetType: 'PROJECT',
        targetId: existing.subProject.project_id
      });
    }

    await logAudit({
      tx,
      action: 'MODULE_SUBMITTED_FOR_REVIEW',
      performedById: user.id,
      entityType: 'MODULE',
      entityId: moduleId,
      previousValue: { status: existing.status },
      updatedValue: { status: 'UNDER_REVIEW', completion_summary }
    });

    return m;
  });

  return enrichModule(updated);
}

async function reviewModuleCompletion(adminUser, moduleId, { approved, feedback }) {
  assertAdmin(adminUser);
  const existing = await prisma.projectModule.findUnique({
    where: { id: moduleId },
    include: { subProject: true, assignedTo: true }
  });
  if (!existing) throw createErr('Module not found.', 404, 'NOT_FOUND');

  const updated = await prisma.$transaction(async (tx) => {
    const m = await tx.projectModule.update({
      where: { id: moduleId },
      data: {
        status: approved ? 'COMPLETED' : 'IN_PROGRESS',
        actual_completion_date: approved ? new Date() : null,
        progress_percent: approved ? 100 : Math.min(existing.progress_percent, 90),
        review_feedback: feedback?.trim() || null
      },
      include: fullProjectInclude.subProjects.include.modules.include
    });

    if (existing.assigned_to_id) {
      await createNotification({
        tx,
        userId: existing.assigned_to_id,
        userName: existing.assignedTo?.name || 'Employee',
        type: approved ? 'MODULE_APPROVED' : 'MODULE_RETURNED',
        title: approved ? `Approved: ${m.name}` : `Returned for Work: ${m.name}`,
        message: feedback?.trim() || (approved ? 'Module marked Completed.' : 'Please address review feedback.'),
        targetType: 'PROJECT',
        targetId: existing.subProject.project_id
      });
    }

    await logAudit({
      tx,
      action: approved ? 'MODULE_COMPLETION_APPROVED' : 'MODULE_COMPLETION_RETURNED',
      performedById: adminUser.id,
      entityType: 'MODULE',
      entityId: moduleId,
      previousValue: { status: existing.status },
      updatedValue: { status: m.status },
      reason: feedback?.trim() || null
    });

    return m;
  });

  return enrichModule(updated);
}

async function addModuleDependency(
  user,
  dependentModuleId,
  { source_module_id, dependency_type = 'FS', lag_days = 0, description, owner_name }
) {
  const dependent = await prisma.projectModule.findUnique({
    where: { id: dependentModuleId },
    include: { subProject: { include: { collaborators: true } } }
  });
  if (!dependent) throw createErr('Dependent module not found.', 404, 'NOT_FOUND');

  if (user.role !== 'ADMIN' && !isUserAssignedToSubProject(dependent.subProject, user.id)) {
    throw createErr('Forbidden.', 403, 'FORBIDDEN');
  }

  const source = await prisma.projectModule.findUnique({
    where: { id: source_module_id },
    include: { subProject: true }
  });
  if (!source) throw createErr('Source module not found.', 404, 'NOT_FOUND');

  if (source.subProject.project_id !== dependent.subProject.project_id) {
    throw createErr('Dependencies must stay within the same parent project.', 400, 'VALIDATION_ERROR');
  }

  if (source.sub_project_id !== dependent.sub_project_id && user.role !== 'ADMIN') {
    throw createErr(
      'Cross-sub-project dependencies require administrator authorization.',
      403,
      'ADMIN_REQUIRED'
    );
  }

  const projectDeps = await prisma.moduleDependency.findMany({
    where: { dependentModule: { subProject: { project_id: dependent.subProject.project_id } } }
  });

  if (createsDependencyCycle(projectDeps, source_module_id, dependentModuleId)) {
    throw createErr('Circular dependency detected and prevented.', 400, 'CIRCULAR_DEPENDENCY');
  }

  const dep = await prisma.moduleDependency.create({
    data: {
      source_module_id,
      dependent_module_id: dependentModuleId,
      dependency_type: DEP_TYPES.includes(dependency_type) ? dependency_type : 'FS',
      lag_days: parseInt(lag_days, 10) || 0,
      description: description?.trim() || null,
      owner_name: owner_name?.trim() || user.name
    }
  });

  await logAudit({
    action: 'DEPENDENCY_ADDED',
    performedById: user.id,
    entityType: 'MODULE',
    entityId: dependentModuleId,
    updatedValue: dep
  });

  return dep;
}

async function deleteModuleDependency(user, dependencyId) {
  const dep = await prisma.moduleDependency.findUnique({
    where: { id: dependencyId },
    include: { dependentModule: { include: { subProject: { include: { collaborators: true } } } } }
  });
  if (!dep) throw createErr('Dependency not found.', 404, 'NOT_FOUND');

  if (
    user.role !== 'ADMIN' &&
    !isUserAssignedToSubProject(dep.dependentModule.subProject, user.id)
  ) {
    throw createErr('Forbidden.', 403, 'FORBIDDEN');
  }

  await prisma.moduleDependency.delete({ where: { id: dependencyId } });
  return { id: dependencyId };
}

async function addModuleMilestone(user, moduleId, { title, target_date }) {
  const mod = await prisma.projectModule.findUnique({
    where: { id: moduleId },
    include: { subProject: { include: { collaborators: true } } }
  });
  if (!mod) throw createErr('Module not found.', 404, 'NOT_FOUND');
  if (user.role !== 'ADMIN' && !isUserAssignedToSubProject(mod.subProject, user.id)) {
    throw createErr('Forbidden.', 403, 'FORBIDDEN');
  }
  if (!title?.trim() || !target_date) {
    throw createErr('Milestone title and target date are required.', 400, 'VALIDATION_ERROR');
  }

  return prisma.moduleMilestone.create({
    data: {
      module_id: moduleId,
      title: title.trim(),
      target_date: new Date(target_date)
    }
  });
}

async function addModuleNote(user, moduleId, { note }) {
  const mod = await prisma.projectModule.findUnique({
    where: { id: moduleId },
    include: { subProject: { include: { collaborators: true } } }
  });
  if (!mod) throw createErr('Module not found.', 404, 'NOT_FOUND');
  if (user.role !== 'ADMIN' && !isUserAssignedToSubProject(mod.subProject, user.id)) {
    throw createErr('Forbidden.', 403, 'FORBIDDEN');
  }
  if (!note?.trim()) throw createErr('Note text is required.', 400, 'VALIDATION_ERROR');

  return prisma.moduleNote.create({
    data: {
      module_id: moduleId,
      author_name: user.name || user.email,
      note: note.trim()
    }
  });
}

/**
 * Deadline Extension Requests (Employee requests, Admin approves/rejects)
 */
async function createExtensionRequest(
  user,
  { entity_type, sub_project_id, module_id, requested_deadline, reason }
) {
  if (!requested_deadline || !reason?.trim()) {
    throw createErr('Requested deadline and reason are required.', 400, 'VALIDATION_ERROR');
  }
  const reqDate = new Date(requested_deadline);
  if (isNaN(reqDate.getTime())) throw createErr('Invalid date.', 400, 'VALIDATION_ERROR');

  let currentDeadline;
  let targetName = '';
  if (entity_type === 'SUB_PROJECT' && sub_project_id) {
    const sub = await prisma.subProject.findUnique({ where: { id: sub_project_id } });
    if (!sub) throw createErr('Sub-project not found.', 404, 'NOT_FOUND');
    currentDeadline = sub.current_deadline;
    targetName = sub.name;
  } else if (entity_type === 'MODULE' && module_id) {
    const mod = await prisma.projectModule.findUnique({ where: { id: module_id } });
    if (!mod) throw createErr('Module not found.', 404, 'NOT_FOUND');
    currentDeadline = mod.planned_end_date;
    targetName = mod.name;
  } else {
    throw createErr('Valid entity_type and target ID required.', 400, 'VALIDATION_ERROR');
  }

  const reqRecord = await prisma.deadlineExtensionRequest.create({
    data: {
      entity_type,
      sub_project_id: sub_project_id || null,
      module_id: module_id || null,
      requested_by_id: user.id,
      current_deadline: currentDeadline,
      requested_deadline: reqDate,
      reason: reason.trim()
    }
  });

  const admins = await prisma.user.findMany({ where: { role: 'ADMIN' } });
  for (const adm of admins) {
    await createNotification({
      userId: adm.id,
      userName: adm.name,
      type: 'EXTENSION_REQUEST',
      title: `Deadline Extension Request: ${targetName}`,
      message: `${user.name} requested extension to ${reqDate.toISOString().slice(0, 10)}. Reason: ${reason.trim()}`,
      targetType: 'EXTENSION_REQUEST',
      targetId: reqRecord.id
    });
  }

  return reqRecord;
}

async function listExtensionRequests(user) {
  const where = user.role === 'ADMIN' ? {} : { requested_by_id: user.id };
  return prisma.deadlineExtensionRequest.findMany({
    where,
    include: {
      subProject: { select: { id: true, name: true, project_id: true } },
      module: { select: { id: true, name: true, sub_project_id: true } },
      requestedBy: { select: { id: true, name: true, email: true } },
      reviewedBy: { select: { id: true, name: true } }
    },
    orderBy: { created_at: 'desc' }
  });
}

async function reviewExtensionRequest(adminUser, requestId, { approved, review_reason }) {
  assertAdmin(adminUser);
  if (!review_reason?.trim()) {
    throw createErr('Review reason is mandatory.', 400, 'VALIDATION_ERROR');
  }

  const reqRecord = await prisma.deadlineExtensionRequest.findUnique({
    where: { id: requestId },
    include: { requestedBy: true }
  });
  if (!reqRecord) throw createErr('Extension request not found.', 404, 'NOT_FOUND');

  if (approved) {
    if (reqRecord.entity_type === 'SUB_PROJECT' && reqRecord.sub_project_id) {
      await reviseSubProjectDeadline(adminUser, reqRecord.sub_project_id, {
        revised_deadline: reqRecord.requested_deadline,
        reason: `Approved extension request: ${review_reason.trim()}`
      });
    } else if (reqRecord.entity_type === 'MODULE' && reqRecord.module_id) {
      await updateModule(adminUser, reqRecord.module_id, {
        planned_end_date: reqRecord.requested_deadline,
        schedule_reason: `Approved extension request: ${review_reason.trim()}`
      });
    }
  }

  const updated = await prisma.deadlineExtensionRequest.update({
    where: { id: requestId },
    data: {
      status: approved ? 'APPROVED' : 'REJECTED',
      reviewed_by_id: adminUser.id,
      review_reason: review_reason.trim(),
      reviewed_at: new Date()
    }
  });

  await createNotification({
    userId: reqRecord.requested_by_id,
    userName: reqRecord.requestedBy?.name || 'Employee',
    type: approved ? 'EXTENSION_APPROVED' : 'EXTENSION_REJECTED',
    title: `Extension Request ${approved ? 'Approved' : 'Rejected'}`,
    message: review_reason.trim(),
    targetType: 'EXTENSION_REQUEST',
    targetId: requestId
  });

  return updated;
}

/**
 * Tab 2 of Project Workspace: Attendance & Contributions linked to this project
 */
async function getProjectContributions(user, projectId, { employee_id, sub_project_id, module_id, start_date, end_date } = {}) {
  // Verify access first
  await getProjectWorkspace(user, projectId);

  const where = {
    project_id: projectId,
    is_draft: false
  };
  if (user.role !== 'ADMIN') {
    where.user_id = user.id;
  } else if (employee_id) {
    where.user_id = employee_id;
  }
  if (sub_project_id) where.sub_project_id = sub_project_id;
  if (module_id) where.module_id = module_id;
  if (start_date || end_date) {
    where.contribution_date = {};
    if (start_date) where.contribution_date.gte = start_date;
    if (end_date) where.contribution_date.lte = end_date;
  }

  return prisma.dailyContribution.findMany({
    where,
    include: {
      user: { select: { id: true, name: true, email: true } },
      session: true,
      subProject: { select: { id: true, name: true } },
      module: { select: { id: true, name: true, status: true, progress_percent: true } }
    },
    orderBy: { created_at: 'desc' }
  });
}

/**
 * Admin Executive Dashboard, Reports & Audit Logs
 */
async function getAdminDashboardOverview() {
  const { getLocalDateString } = require('../../utils/attendanceCalculator');
  const todayStr = getLocalDateString(new Date(), 'Asia/Kolkata');

  const [projects, sessionsToday, pendingExtensions, pendingExceptions, recentContributions] =
    await Promise.all([
      prisma.project.findMany({ where: { is_archived: false }, include: fullProjectInclude }),
      prisma.attendanceSession.findMany({
        where: { session_date: todayStr },
        include: { contributions: { where: { is_draft: false } }, user: { select: { id: true, name: true } } }
      }),
      prisma.deadlineExtensionRequest.count({ where: { status: 'PENDING' } }),
      prisma.attendanceException.count({ where: { status: 'PENDING' } }),
      prisma.dailyContribution.findMany({
        where: { is_draft: false },
        take: 12,
        orderBy: { created_at: 'desc' },
        include: {
          user: { select: { id: true, name: true } },
          project: { select: { id: true, name: true } },
          module: { select: { id: true, name: true } }
        }
      })
    ]);

  const enriched = projects.map((p) => enrichProject(p));
  const activeProjects = enriched.filter((p) => p.status !== 'COMPLETED').length;
  const completedProjects = enriched.filter((p) => p.status === 'COMPLETED').length;
  const overdueProjects = enriched.filter((p) => p.stats.is_overdue).length;
  const approachingDeadlines = enriched.filter(
    (p) => !p.stats.is_overdue && p.stats.days_remaining <= 7 && p.status !== 'COMPLETED'
  ).length;
  const blockedModules = enriched.reduce((sum, p) => sum + p.stats.blocked_modules, 0);

  const checkedInToday = sessionsToday.length;
  const checkedOutToday = sessionsToday.filter((s) => s.status === 'CHECKED_OUT').length;
  const pendingContributions = sessionsToday.filter((s) => s.contributions.length === 0).length;

  return {
    metrics: {
      active_projects: activeProjects,
      approaching_deadlines: approachingDeadlines,
      overdue_projects: overdueProjects,
      completed_projects: completedProjects,
      checked_in_today: checkedInToday,
      checked_out_today: checkedOutToday,
      pending_daily_contributions: pendingContributions,
      blocked_modules: blockedModules,
      pending_extension_requests: pendingExtensions,
      pending_attendance_exceptions: pendingExceptions
    },
    projects: enriched,
    recent_contributions: recentContributions
  };
}

async function getAuditLogs({ entity_type, entity_id, limit = 100 } = {}) {
  const where = {};
  if (entity_type) where.entity_type = entity_type;
  if (entity_id) where.entity_id = entity_id;

  return prisma.auditLog.findMany({
    where,
    include: { performedBy: { select: { id: true, name: true, email: true } } },
    orderBy: { created_at: 'desc' },
    take: Math.min(250, parseInt(limit, 10) || 100)
  });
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
