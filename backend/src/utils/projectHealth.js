/**
 * Effort-weighted progress, overdue detection, health indicator,
 * and circular-dependency checks for Project -> SubProject -> Module.
 */

function isModuleOverdue(mod, now = new Date()) {
  if (!mod) return false;
  if (mod.status === 'COMPLETED' || mod.status === 'CANCELLED') return false;
  const end = new Date(mod.planned_end_date);
  return end.getTime() < now.getTime();
}

function computeEffortWeightedProgress(modules = []) {
  const active = modules.filter((m) => m.status !== 'CANCELLED');
  if (active.length === 0) return 0;

  let totalWeight = 0;
  let weightedSum = 0;
  for (const m of active) {
    const weight =
      typeof m.estimated_effort_hours === 'number' && m.estimated_effort_hours > 0
        ? m.estimated_effort_hours
        : 1.0;
    const pct = m.status === 'COMPLETED' ? 100 : Number(m.progress_percent || 0);
    totalWeight += weight;
    weightedSum += weight * pct;
  }

  return totalWeight > 0 ? Math.round(weightedSum / totalWeight) : 0;
}

function computeHealth({
  status,
  progress,
  currentDeadline,
  modules = [],
  now = new Date()
}) {
  if (status === 'COMPLETED') return 'COMPLETED';

  const activeModules = modules.filter((m) => m.status !== 'CANCELLED');
  const blockedCount = activeModules.filter((m) => m.status === 'BLOCKED').length;
  if (blockedCount > 0 || status === 'ON_HOLD') {
    return 'BLOCKED';
  }

  const deadlineDate = currentDeadline ? new Date(currentDeadline) : null;
  const overdueModules = activeModules.filter((m) => isModuleOverdue(m, now)).length;
  if (
    (deadlineDate && deadlineDate.getTime() < now.getTime() && progress < 100) ||
    overdueModules > 0
  ) {
    return 'DELAYED';
  }

  if (deadlineDate) {
    const daysRemaining = (deadlineDate.getTime() - now.getTime()) / (1000 * 60 * 60 * 24);
    if (daysRemaining <= 5 && progress < 70) {
      return 'AT_RISK';
    }
  }

  return 'ON_TRACK';
}

function enrichModule(mod, now = new Date()) {
  const overdue = isModuleOverdue(mod, now);
  const daysRemaining = Math.ceil(
    (new Date(mod.planned_end_date).getTime() - now.getTime()) / (1000 * 60 * 60 * 24)
  );
  return {
    ...mod,
    is_overdue: overdue,
    days_remaining: daysRemaining,
    schedule_shifted:
      new Date(mod.planned_end_date).getTime() !== new Date(mod.baseline_end_date).getTime() ||
      new Date(mod.planned_start_date).getTime() !== new Date(mod.baseline_start_date).getTime()
  };
}

function enrichSubProject(sub, now = new Date()) {
  const modules = (sub.modules || []).map((m) => enrichModule(m, now));
  const active = modules.filter((m) => m.status !== 'CANCELLED');
  const completedCount = active.filter((m) => m.status === 'COMPLETED').length;
  const blockedCount = active.filter((m) => m.status === 'BLOCKED').length;
  const overdueCount = active.filter((m) => m.is_overdue).length;
  const progress = computeEffortWeightedProgress(active);
  const isOverdue =
    sub.status !== 'COMPLETED' &&
    sub.status !== 'ARCHIVED' &&
    new Date(sub.current_deadline).getTime() < now.getTime();
  const daysRemaining = Math.ceil(
    (new Date(sub.current_deadline).getTime() - now.getTime()) / (1000 * 60 * 60 * 24)
  );
  const originalMs = new Date(sub.original_deadline).getTime();
  const currentMs = new Date(sub.current_deadline).getTime();
  const scheduleVarianceDays = Math.round((currentMs - originalMs) / (1000 * 60 * 60 * 24));

  const health = computeHealth({
    status: sub.status,
    progress,
    currentDeadline: sub.current_deadline,
    modules: active,
    now
  });

  return {
    ...sub,
    modules,
    stats: {
      total_modules: active.length,
      completed_modules: completedCount,
      blocked_modules: blockedCount,
      overdue_modules: overdueCount,
      progress_percent: progress,
      is_overdue: isOverdue,
      days_remaining: daysRemaining,
      schedule_variance_days: scheduleVarianceDays,
      health
    }
  };
}

function enrichProject(project, now = new Date()) {
  const subProjects = (project.subProjects || []).map((s) => enrichSubProject(s, now));
  const allModules = subProjects.flatMap((s) => s.modules || []);
  const activeModules = allModules.filter((m) => m.status !== 'CANCELLED');
  const progress = computeEffortWeightedProgress(activeModules);
  const daysRemaining = Math.ceil(
    (new Date(project.current_deadline).getTime() - now.getTime()) / (1000 * 60 * 60 * 24)
  );
  const extensionDays = Math.round(
    (new Date(project.current_deadline).getTime() - new Date(project.original_deadline).getTime()) /
      (1000 * 60 * 60 * 24)
  );
  const isOverdue =
    project.status !== 'COMPLETED' &&
    project.status !== 'ARCHIVED' &&
    new Date(project.current_deadline).getTime() < now.getTime();

  const health = computeHealth({
    status: project.status,
    progress,
    currentDeadline: project.current_deadline,
    modules: activeModules,
    now
  });

  return {
    ...project,
    subProjects,
    stats: {
      sub_project_count: subProjects.filter((s) => !s.is_archived).length,
      total_modules: activeModules.length,
      completed_modules: activeModules.filter((m) => m.status === 'COMPLETED').length,
      blocked_modules: activeModules.filter((m) => m.status === 'BLOCKED').length,
      overdue_modules: activeModules.filter((m) => m.is_overdue).length,
      progress_percent: progress,
      days_remaining: daysRemaining,
      extension_days: extensionDays,
      is_overdue: isOverdue,
      health
    }
  };
}

/**
 * Returns true if adding edge (sourceId -> dependentId) creates a cycle.
 */
function createsDependencyCycle(existingEdges, sourceId, dependentId) {
  if (sourceId === dependentId) return true;
  const adj = new Map();
  for (const e of existingEdges) {
    if (!adj.has(e.source_module_id)) adj.set(e.source_module_id, []);
    adj.get(e.source_module_id).push(e.dependent_module_id);
  }
  // Check if sourceId is reachable from dependentId
  const visited = new Set();
  const stack = [dependentId];
  while (stack.length > 0) {
    const curr = stack.pop();
    if (curr === sourceId) return true;
    if (visited.has(curr)) continue;
    visited.add(curr);
    const nexts = adj.get(curr) || [];
    for (const n of nexts) stack.push(n);
  }
  return false;
}

module.exports = {
  isModuleOverdue,
  computeEffortWeightedProgress,
  computeHealth,
  enrichModule,
  enrichSubProject,
  enrichProject,
  createsDependencyCycle
};
