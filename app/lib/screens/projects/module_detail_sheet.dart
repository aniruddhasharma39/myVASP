import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/projects_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/daily_contribution_sheet.dart';

class ModuleDetailSheet extends StatefulWidget {
  final Map<String, dynamic> project;
  final Map<String, dynamic> subProject;
  final Map<String, dynamic> module;

  const ModuleDetailSheet({
    super.key,
    required this.project,
    required this.subProject,
    required this.module,
  });

  static Future<void> show(
    BuildContext context, {
    required Map<String, dynamic> project,
    required Map<String, dynamic> subProject,
    required Map<String, dynamic> module,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ModuleDetailSheet(
        project: project,
        subProject: subProject,
        module: module,
      ),
    );
  }

  @override
  State<ModuleDetailSheet> createState() => _ModuleDetailSheetState();
}

class _ModuleDetailSheetState extends State<ModuleDetailSheet> {
  final _noteCtrl = TextEditingController();
  bool _saving = false;

  static const _employeeStatuses = [
    'NOT_STARTED',
    'PLANNED',
    'IN_PROGRESS',
    'ON_HOLD',
    'BLOCKED',
  ];

  static const _adminStatuses = [
    'NOT_STARTED',
    'PLANNED',
    'IN_PROGRESS',
    'ON_HOLD',
    'BLOCKED',
    'UNDER_REVIEW',
    'COMPLETED',
    'CANCELLED',
  ];

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  String _fmtDate(dynamic iso) {
    if (iso == null) return '-';
    try {
      return DateFormat('dd MMM yyyy').format(DateTime.parse(iso.toString()).toLocal());
    } catch (_) {
      return '-';
    }
  }

  Map<String, dynamic> _liveModule(ProjectsProvider pp) {
    final ws = pp.activeWorkspace;
    if (ws != null) {
      for (final s in (ws['subProjects'] as List<dynamic>? ?? [])) {
        for (final m in (s['modules'] as List<dynamic>? ?? [])) {
          if (m['id'] == widget.module['id']) {
            return Map<String, dynamic>.from(m as Map);
          }
        }
      }
    }
    return widget.module;
  }

  Future<void> _changeStatus(String newStatus, Map<String, dynamic> mod) async {
    String? blockerReason;
    String? blockerImpact;

    if (newStatus == 'BLOCKED' || newStatus == 'ON_HOLD') {
      final reasonCtrl = TextEditingController(text: mod['blocker_reason']?.toString() ?? '');
      final impactCtrl = TextEditingController(text: mod['blocker_impact']?.toString() ?? '');
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Mark ${AppTheme.statusLabel(newStatus)}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Mandatory Reason *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: impactCtrl,
                decoration: const InputDecoration(
                  labelText: 'Impact on Timeline / Deliverables',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (reasonCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      blockerReason = reasonCtrl.text.trim();
      blockerImpact = impactCtrl.text.trim();
    }

    if (!mounted) return;
    setState(() => _saving = true);
    final pp = context.read<ProjectsProvider>();
    final ok = await pp.updateModule(widget.project['id'].toString(), mod['id'].toString(), {
      'status': newStatus,
      'blocker_reason': ?blockerReason,
      'blocker_impact': ?blockerImpact,
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(pp.errorMessage ?? 'Failed to update status.')),
      );
    }
  }

  Future<void> _adjustSchedule(Map<String, dynamic> mod) async {
    DateTime start = DateTime.tryParse(mod['planned_start_date'].toString()) ?? DateTime.now();
    DateTime end = DateTime.tryParse(mod['planned_end_date'].toString()) ?? DateTime.now();
    final subDeadline = DateTime.tryParse(widget.subProject['current_deadline'].toString()) ??
        DateTime.now().add(const Duration(days: 60));
    final reasonCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Adjust Module Schedule'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Sub-project deadline: ${DateFormat('dd MMM yyyy').format(subDeadline)}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final p = await showDatePicker(
                          context: ctx,
                          initialDate: start,
                          firstDate: DateTime(2024),
                          lastDate: subDeadline,
                        );
                        if (p != null) setD(() => start = p);
                      },
                      child: Text('Start: ${DateFormat('dd MMM').format(start)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final p = await showDatePicker(
                          context: ctx,
                          initialDate: end.isAfter(subDeadline) ? subDeadline : end,
                          firstDate: start,
                          lastDate: subDeadline,
                        );
                        if (p != null) setD(() => end = p);
                      },
                      child: Text('End: ${DateFormat('dd MMM').format(end)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reason for schedule adjustment',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final pp = context.read<ProjectsProvider>();
                final ok = await pp.updateModule(
                  widget.project['id'].toString(),
                  mod['id'].toString(),
                  {
                    'planned_start_date': start.toIso8601String(),
                    'planned_end_date': end.toIso8601String(),
                    'schedule_reason': reasonCtrl.text.trim(),
                  },
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted && !ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(pp.errorMessage ?? 'Schedule update failed.')),
                  );
                }
              },
              child: const Text('Save Schedule'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddDependencyDialog(Map<String, dynamic> mod) async {
    final allModules = <Map<String, dynamic>>[];
    for (final s in (widget.project['subProjects'] as List<dynamic>? ?? [])) {
      for (final m in (s['modules'] as List<dynamic>? ?? [])) {
        if (m['id'] != mod['id']) {
          allModules.add({
            ...Map<String, dynamic>.from(m as Map),
            'sub_name': s['name'],
          });
        }
      }
    }
    if (allModules.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create at least one other module first.')),
      );
      return;
    }

    String sourceId = allModules.first['id'].toString();
    String depType = 'FS';
    final descCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Add Dependency'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: sourceId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Depends On (Source Module)',
                  border: OutlineInputBorder(),
                ),
                items: allModules
                    .map((m) => DropdownMenuItem(
                          value: m['id'].toString(),
                          child: Text('${m['sub_name']} / ${m['name']}', overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setD(() => sourceId = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: depType,
                decoration: const InputDecoration(
                  labelText: 'Dependency Type',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'FS', child: Text('Finish-to-Start (FS)')),
                  DropdownMenuItem(value: 'SS', child: Text('Start-to-Start (SS)')),
                  DropdownMenuItem(value: 'FF', child: Text('Finish-to-Finish (FF)')),
                  DropdownMenuItem(value: 'SF', child: Text('Start-to-Finish (SF)')),
                ],
                onChanged: (v) {
                  if (v != null) setD(() => depType = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final pp = context.read<ProjectsProvider>();
                final ok = await pp.addDependency(
                  widget.project['id'].toString(),
                  mod['id'].toString(),
                  {
                    'source_module_id': sourceId,
                    'dependency_type': depType,
                    'description': descCtrl.text.trim(),
                  },
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted && !ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(pp.errorMessage ?? 'Could not add dependency.')),
                  );
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSubmitCompletionDialog(Map<String, dynamic> mod) async {
    final summaryCtrl = TextEditingController();
    final deliverablesCtrl = TextEditingController();
    final obsCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Submit Module for Completion Review'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: summaryCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Completion Summary *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: deliverablesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Final Deliverables',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: obsCtrl,
                decoration: const InputDecoration(
                  labelText: 'Pending Observations (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (summaryCtrl.text.trim().isEmpty) return;
              final pp = context.read<ProjectsProvider>();
              final ok = await pp.submitModuleCompletion(
                widget.project['id'].toString(),
                mod['id'].toString(),
                {
                  'completion_summary': summaryCtrl.text.trim(),
                  'final_deliverables': deliverablesCtrl.text.trim(),
                  'pending_observations': obsCtrl.text.trim(),
                },
              );
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted && ok) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Submitted for Admin review.')),
                );
              }
            },
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }

  Future<void> _showReviewDialog(Map<String, dynamic> mod, bool approved) async {
    final fbCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(approved ? 'Approve Module Completion' : 'Return Module for Further Work'),
        content: TextField(
          controller: fbCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Review Feedback',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await context.read<ProjectsProvider>().reviewModuleCompletion(
                    widget.project['id'].toString(),
                    mod['id'].toString(),
                    approved,
                    fbCtrl.text.trim(),
                  );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(approved ? 'Approve' : 'Return'),
          ),
        ],
      ),
    );
  }

  Future<void> _showMilestoneDialog(Map<String, dynamic> mod) async {
    final titleCtrl = TextEditingController();
    DateTime target = DateTime.tryParse(mod['planned_end_date'].toString()) ?? DateTime.now();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Add Milestone'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Milestone Title *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final p = await showDatePicker(
                    context: ctx,
                    initialDate: target,
                    firstDate: DateTime(2024),
                    lastDate: DateTime(2035),
                  );
                  if (p != null) setD(() => target = p);
                },
                icon: const Icon(Icons.diamond_outlined),
                label: Text('Target: ${DateFormat('dd MMM yyyy').format(target)}'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                await context.read<ProjectsProvider>().addMilestone(
                      widget.project['id'].toString(),
                      mod['id'].toString(),
                      titleCtrl.text.trim(),
                      target.toIso8601String(),
                    );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Add Milestone'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pp = context.watch<ProjectsProvider>();
    final isAdmin = context.watch<AuthProvider>().isAdmin;
    final mod = _liveModule(pp);
    final status = mod['status']?.toString() ?? 'PLANNED';
    final deps = (mod['dependenciesAsDependent'] as List<dynamic>? ?? []);
    final milestones = (mod['milestones'] as List<dynamic>? ?? []);
    final notes = (mod['notes'] as List<dynamic>? ?? []);
    final revisions = (mod['scheduleRevisions'] as List<dynamic>? ?? []);
    final statusOptions = isAdmin ? _adminStatuses : _employeeStatuses;

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.85,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Breadcrumb
            Text(
              'Projects / ${widget.project['name']} / ${widget.subProject['name']} / ${mod['name']}',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    mod['name']?.toString() ?? '',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
                AppTheme.statusBadge(status),
                if (mod['is_overdue'] == true) ...[
                  const SizedBox(width: 6),
                  AppTheme.statusBadge('OVERDUE'),
                ],
              ],
            ),
            if ((mod['description'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(mod['description'].toString(), style: TextStyle(color: Colors.grey.shade700)),
            ],
            const SizedBox(height: 14),

            // Progress & Quick Actions
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DropdownButton<String>(
                  value: statusOptions.contains(status) ? status : statusOptions.first,
                  items: statusOptions
                      .map((s) => DropdownMenuItem(value: s, child: Text(AppTheme.statusLabel(s))))
                      .toList(),
                  onChanged: _saving
                      ? null
                      : (v) {
                          if (v != null && v != status) _changeStatus(v, mod);
                        },
                ),
                OutlinedButton.icon(
                  onPressed: () => _adjustSchedule(mod),
                  icon: const Icon(Icons.date_range, size: 16),
                  label: const Text('Adjust Dates'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () {
                    DailyContributionSheet.show(
                      context,
                      projectId: widget.project['id'].toString(),
                      subProjectId: widget.subProject['id'].toString(),
                      moduleId: mod['id'].toString(),
                    );
                  },
                  icon: const Icon(Icons.add_chart, size: 16),
                  label: const Text('Log Contribution'),
                ),
                if (status != 'COMPLETED' && status != 'UNDER_REVIEW')
                  FilledButton.icon(
                    onPressed: () => _showSubmitCompletionDialog(mod),
                    icon: const Icon(Icons.task_alt, size: 16),
                    label: const Text('Submit Completion'),
                  ),
              ],
            ),
            if (isAdmin && status == 'UNDER_REVIEW') ...[
              const SizedBox(height: 12),
              Card(
                color: Colors.purple.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Completion Review Pending', style: TextStyle(fontWeight: FontWeight.bold)),
                      if ((mod['completion_summary'] ?? '').toString().isNotEmpty)
                        Text('Summary: ${mod['completion_summary']}'),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          FilledButton.icon(
                            onPressed: () => _showReviewDialog(mod, true),
                            icon: const Icon(Icons.check, size: 16),
                            label: const Text('Approve'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () => _showReviewDialog(mod, false),
                            icon: const Icon(Icons.undo, size: 16),
                            label: const Text('Return for Work'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const Divider(height: 24),

            // Baseline vs Planned vs Actual Dates
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                Text('Baseline: ${_fmtDate(mod['baseline_start_date'])} → ${_fmtDate(mod['baseline_end_date'])}'),
                Text(
                  'Planned: ${_fmtDate(mod['planned_start_date'])} → ${_fmtDate(mod['planned_end_date'])}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text('Effort: ${mod['estimated_effort_hours'] ?? 8} hrs'),
                Text('Progress: ${mod['progress_percent'] ?? 0}%'),
              ],
            ),
            if ((mod['blocker_reason'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red.shade200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Blocker: ${mod['blocker_reason']}',
                        style: TextStyle(color: Colors.red.shade900, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 24),

            // Dependencies
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Dependencies', style: TextStyle(fontWeight: FontWeight.bold)),
                TextButton.icon(
                  onPressed: () => _showAddDependencyDialog(mod),
                  icon: const Icon(Icons.link, size: 16),
                  label: const Text('Add Dependency'),
                ),
              ],
            ),
            if (deps.isEmpty)
              const Text('No dependencies defined.', style: TextStyle(fontSize: 12, color: Colors.grey))
            else
              ...deps.map((d) {
                final src = d['sourceModule'] as Map<String, dynamic>?;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.link, size: 18),
                  title: Text('${src?['name'] ?? 'Module'} (${d['dependency_type']})'),
                  subtitle: Text(d['description']?.toString() ?? ''),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () => pp.deleteDependency(
                      widget.project['id'].toString(),
                      d['id'].toString(),
                    ),
                  ),
                );
              }),
            const Divider(height: 24),

            // Milestones
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Milestones', style: TextStyle(fontWeight: FontWeight.bold)),
                TextButton.icon(
                  onPressed: () => _showMilestoneDialog(mod),
                  icon: const Icon(Icons.diamond_outlined, size: 16),
                  label: const Text('Add Milestone'),
                ),
              ],
            ),
            if (milestones.isEmpty)
              const Text('No milestones yet.', style: TextStyle(fontSize: 12, color: Colors.grey))
            else
              ...milestones.map((ms) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.diamond, size: 16, color: Colors.amber),
                    title: Text(ms['title']?.toString() ?? ''),
                    trailing: Text(_fmtDate(ms['target_date']), style: const TextStyle(fontSize: 12)),
                  )),
            const Divider(height: 24),

            // Timeline Notes
            const Text('Timeline Notes', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _noteCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Add a timeline note...',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    if (_noteCtrl.text.trim().isEmpty) return;
                    await pp.addNote(
                      widget.project['id'].toString(),
                      mod['id'].toString(),
                      _noteCtrl.text.trim(),
                    );
                    _noteCtrl.clear();
                  },
                  child: const Text('Post'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...notes.map((n) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.chat_bubble_outline, size: 16),
                  title: Text(n['note']?.toString() ?? ''),
                  subtitle: Text('${n['author_name']} • ${_fmtDate(n['created_at'])}'),
                )),

            if (revisions.isNotEmpty) ...[
              const Divider(height: 24),
              const Text('Schedule Revision History', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              ...revisions.map((r) => Text(
                    '• ${_fmtDate(r['previous_end'])} → ${_fmtDate(r['new_end'])} (${r['changed_by_name']}): ${r['reason']}',
                    style: const TextStyle(fontSize: 12),
                  )),
            ],
          ],
        ),
      ),
    );
  }
}
