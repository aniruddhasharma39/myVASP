import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/procurement_provider.dart';
import '../../providers/projects_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/daily_contribution_sheet.dart';
import '../../widgets/vasp_app_bar.dart';
import '../orders/create_order_sheet.dart';
import '../orders/order_detail_screen.dart';
import 'gantt_chart_widget.dart';
import 'module_detail_sheet.dart';

enum WorkspaceViewMode { overview, list, kanban, gantt, timeline }

class ProjectWorkspaceScreen extends StatefulWidget {
  final String projectId;
  final String initialTitle;

  const ProjectWorkspaceScreen({
    super.key,
    required this.projectId,
    required this.initialTitle,
  });

  @override
  State<ProjectWorkspaceScreen> createState() => _ProjectWorkspaceScreenState();
}

class _ProjectWorkspaceScreenState extends State<ProjectWorkspaceScreen> {
  WorkspaceViewMode _viewMode = WorkspaceViewMode.overview;
  String? _contribEmployeeFilter;
  String? _contribSubFilter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pp = context.read<ProjectsProvider>();
      final proc = context.read<ProcurementProvider>();
      pp.fetchWorkspace(widget.projectId);
      pp.fetchProjectContributions(widget.projectId);
      proc.fetchOrders(projectId: widget.projectId);
      proc.fetchProjectFinancials(widget.projectId);
      if (context.read<AuthProvider>().isAdmin) {
        final ap = context.read<AdminProvider>();
        if (ap.allUsers.isEmpty) ap.fetchUsers();
      }
    });
  }

  String _fmtDate(dynamic iso) {
    if (iso == null) return '-';
    try {
      return DateFormat('dd MMM yyyy').format(DateTime.parse(iso.toString()).toLocal());
    } catch (_) {
      return '-';
    }
  }

  Future<void> _showAddSubProjectDialog(Map<String, dynamic> project) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final parentDeadline =
        DateTime.tryParse(project['current_deadline'].toString()) ?? DateTime.now().add(const Duration(days: 30));
    DateTime dueDate = parentDeadline;
    final allUsers = context.read<AdminProvider>().allUsers;
    String? assigneeId = allUsers.isNotEmpty ? allUsers.first.id : null;
    final collabIds = <String>{};
    String userSearch = '';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final filteredUsers = allUsers
              .where((u) =>
                  userSearch.isEmpty ||
                  u.name.toLowerCase().contains(userSearch.toLowerCase()) ||
                  u.email.toLowerCase().contains(userSearch.toLowerCase()))
              .toList();

          return AlertDialog(
            title: const Text('Add Sub-Project'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Sub-Project Name *',
                        hintText: 'Custom name (e.g. Firmware, Field Rollout, Legal)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: descCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Description & Responsibilities',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: dueDate.isAfter(parentDeadline) ? parentDeadline : dueDate,
                          firstDate: DateTime(2024),
                          lastDate: parentDeadline, // Visually disables dates after parent deadline
                        );
                        if (picked != null) setD(() => dueDate = picked);
                      },
                      icon: const Icon(Icons.event),
                      label: Text(
                        'Due Date: ${DateFormat('dd MMM yyyy').format(dueDate)} (Max: ${DateFormat('dd MMM yyyy').format(parentDeadline)})',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'Search Employee Directory',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setD(() => userSearch = v),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String?>(
                      initialValue: filteredUsers.any((u) => u.id == assigneeId)
                          ? assigneeId
                          : (filteredUsers.isNotEmpty ? filteredUsers.first.id : null),
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Primary Accountable Employee *',
                        border: OutlineInputBorder(),
                      ),
                      items: filteredUsers
                          .map((u) => DropdownMenuItem<String?>(
                                value: u.id,
                                child: Text('${u.name} (${u.email})', overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) => setD(() => assigneeId = v),
                    ),
                    const SizedBox(height: 10),
                    const Text('Optional Collaborators', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    SizedBox(
                      height: 120,
                      child: ListView(
                        children: allUsers
                            .where((u) => u.id != assigneeId)
                            .map((u) => CheckboxListTile(
                                  dense: true,
                                  value: collabIds.contains(u.id),
                                  title: Text(u.name, style: const TextStyle(fontSize: 12)),
                                  onChanged: (val) => setD(() {
                                    if (val == true) {
                                      collabIds.add(u.id);
                                    } else {
                                      collabIds.remove(u.id);
                                    }
                                  }),
                                ))
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty || assigneeId == null) return;
                  final pp = context.read<ProjectsProvider>();
                  final ok = await pp.createSubProject(widget.projectId, {
                    'name': nameCtrl.text.trim(),
                    'description': descCtrl.text.trim(),
                    'due_date': dueDate.toIso8601String(),
                    'primary_assignee_id': assigneeId,
                    'collaborator_ids': collabIds.toList(),
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted && !ok) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(pp.errorMessage ?? 'Failed to add sub-project.')),
                    );
                  }
                },
                child: const Text('Create Sub-Project'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showReviseDeadlineDialog({
    required String title,
    required DateTime currentDeadline,
    DateTime? maxDeadline,
    required Future<bool> Function(DateTime newDate, String reason) onSubmit,
  }) async {
    DateTime revised = currentDeadline;
    final reasonCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Current Approved Deadline: ${DateFormat('dd MMM yyyy').format(currentDeadline)}'),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final p = await showDatePicker(
                    context: ctx,
                    initialDate: revised,
                    firstDate: DateTime(2024),
                    lastDate: maxDeadline ?? DateTime(2035),
                  );
                  if (p != null) setD(() => revised = p);
                },
                icon: const Icon(Icons.calendar_month),
                label: Text('Revised Deadline: ${DateFormat('dd MMM yyyy').format(revised)}'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Mandatory Revision Reason *',
                  hintText: 'e.g. Hardware procurement delay',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (reasonCtrl.text.trim().isEmpty) return;
                final ok = await onSubmit(revised, reasonCtrl.text.trim());
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted && !ok) {
                  final err = context.read<ProjectsProvider>().errorMessage;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(err ?? 'Could not revise deadline.'),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
                }
              },
              child: const Text('Approve Revision'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddModuleDialog(Map<String, dynamic> sub) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final objCtrl = TextEditingController();
    final delivCtrl = TextEditingController();
    final acceptCtrl = TextEditingController();
    final effortCtrl = TextEditingController(text: '8');
    String priority = 'MEDIUM';

    final subDeadline = DateTime.tryParse(sub['current_deadline'].toString()) ??
        DateTime.now().add(const Duration(days: 14));
    DateTime startDate = DateTime.now();
    if (startDate.isAfter(subDeadline)) startDate = subDeadline;
    DateTime endDate = subDeadline;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Add Module — ${sub['name']}'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Module Name *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Module Description',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final p = await showDatePicker(
                              context: ctx,
                              initialDate: startDate,
                              firstDate: DateTime(2024),
                              lastDate: subDeadline,
                            );
                            if (p != null) setD(() => startDate = p);
                          },
                          child: Text('Start: ${DateFormat('dd MMM').format(startDate)}'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final p = await showDatePicker(
                              context: ctx,
                              initialDate: endDate,
                              firstDate: startDate,
                              lastDate: subDeadline,
                            );
                            if (p != null) setD(() => endDate = p);
                          },
                          child: Text('End: ${DateFormat('dd MMM').format(endDate)}'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: priority,
                          decoration: const InputDecoration(
                            labelText: 'Priority',
                            border: OutlineInputBorder(),
                          ),
                          items: const ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL']
                              .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setD(() => priority = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: effortCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Est. Effort (hrs)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Advanced Settings (Optional)', style: TextStyle(fontSize: 13)),
                    children: [
                      TextField(
                        controller: objCtrl,
                        decoration: const InputDecoration(labelText: 'Objectives', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: delivCtrl,
                        decoration: const InputDecoration(labelText: 'Expected Deliverables', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: acceptCtrl,
                        decoration: const InputDecoration(labelText: 'Acceptance Criteria', border: OutlineInputBorder()),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final pp = context.read<ProjectsProvider>();
                final ok = await pp.createModule(widget.projectId, sub['id'].toString(), {
                  'name': nameCtrl.text.trim(),
                  'description': descCtrl.text.trim(),
                  'objectives': objCtrl.text.trim(),
                  'expected_deliverables': delivCtrl.text.trim(),
                  'acceptance_criteria': acceptCtrl.text.trim(),
                  'priority': priority,
                  'estimated_effort_hours': double.tryParse(effortCtrl.text.trim()) ?? 8.0,
                  'planned_start_date': startDate.toIso8601String(),
                  'planned_end_date': endDate.toIso8601String(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted && !ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(pp.errorMessage ?? 'Failed to create module.')),
                  );
                }
              },
              child: const Text('Create Module'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showExtensionRequestDialog(Map<String, dynamic> sub) async {
    DateTime reqDate =
        (DateTime.tryParse(sub['current_deadline'].toString()) ?? DateTime.now()).add(const Duration(days: 3));
    final reasonCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Request Extension — ${sub['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final p = await showDatePicker(
                    context: ctx,
                    initialDate: reqDate,
                    firstDate: DateTime.now(),
                    lastDate: DateTime(2035),
                  );
                  if (p != null) setD(() => reqDate = p);
                },
                icon: const Icon(Icons.event),
                label: Text('Requested Date: ${DateFormat('dd MMM yyyy').format(reqDate)}'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason *',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (reasonCtrl.text.trim().isEmpty) return;
                final ok = await context.read<ProjectsProvider>().createExtensionRequest({
                  'entity_type': 'SUB_PROJECT',
                  'sub_project_id': sub['id'],
                  'requested_deadline': reqDate.toIso8601String(),
                  'reason': reasonCtrl.text.trim(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted && ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Deadline extension request submitted.')),
                  );
                }
              },
              child: const Text('Submit Request'),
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
    final project = pp.activeWorkspace;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: VaspAppBar(
          title: project?['name']?.toString() ?? widget.initialTitle,
          subtitle: project != null
              ? '${project['project_code']} • ${project['client_name']}'
              : 'VASP Systemic Pvt. Ltd.',
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () {
                final proc = context.read<ProcurementProvider>();
                pp.fetchWorkspace(widget.projectId);
                pp.fetchProjectContributions(widget.projectId);
                proc.fetchOrders(projectId: widget.projectId);
                proc.fetchProjectFinancials(widget.projectId);
              },
            ),
          ],
        ),
        body: pp.isWorkspaceLoading && project == null
            ? const Center(child: CircularProgressIndicator())
            : project == null
                ? Center(child: Text(pp.errorMessage ?? 'Project not found.'))
                : Column(
                    children: [
                      Material(
                        color: Theme.of(context).colorScheme.surface,
                        child: const TabBar(
                          isScrollable: true,
                          tabs: [
                            Tab(icon: Icon(Icons.account_tree_outlined, size: 18), text: 'Project Management'),
                            Tab(icon: Icon(Icons.fact_check_outlined, size: 18), text: 'Attendance & Contributions'),
                            Tab(icon: Icon(Icons.inventory_2_outlined, size: 18), text: 'Orders'),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _buildProjectManagementTab(project, isAdmin),
                            _buildAttendanceContributionsTab(project, isAdmin),
                            _buildProjectOrdersTab(project),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }

  Widget _buildProjectManagementTab(Map<String, dynamic> project, bool isAdmin) {
    final stats = Map<String, dynamic>.from(project['stats'] as Map? ?? {});
    final progress = (stats['progress_percent'] as num?)?.toDouble() ?? 0.0;
    final health = stats['health']?.toString() ?? 'ON_TRACK';
    final subProjects = (project['subProjects'] as List<dynamic>? ?? [])
        .map((s) => Map<String, dynamic>.from(s as Map))
        .where((s) => s['is_archived'] != true)
        .toList();
    final deadlineRevs = (project['deadlineRevisions'] as List<dynamic>? ?? []);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Project Header Card
          Card(
            elevation: 1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppTheme.statusBadge(project['status']?.toString() ?? 'NOT_STARTED'),
                      AppTheme.statusBadge(health),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('Original: ${_fmtDate(project['original_deadline'])}', style: const TextStyle(fontSize: 12)),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('Current: ${_fmtDate(project['current_deadline'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('${stats['days_remaining'] ?? 0}d remaining', style: const TextStyle(fontSize: 12)),
                      ),
                      if (isAdmin)
                        OutlinedButton.icon(
                          onPressed: () {
                            final curr = DateTime.tryParse(project['current_deadline'].toString()) ?? DateTime.now();
                            _showReviseDeadlineDialog(
                              title: 'Revise Parent Project Deadline',
                              currentDeadline: curr,
                              onSubmit: (d, reason) => context
                                  .read<ProjectsProvider>()
                                  .reviseProjectDeadline(widget.projectId, d.toIso8601String(), reason),
                            );
                          },
                          icon: const Icon(Icons.edit_calendar, size: 16),
                          label: const Text('Revise Deadline'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(project['description']?.toString() ?? ''),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Effort-Weighted Progress: ${progress.toInt()}% (${stats['completed_modules'] ?? 0}/${stats['total_modules'] ?? 0} modules)',
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(value: progress / 100.0, minHeight: 8),
                            ),
                          ],
                        ),
                      ),
                      if (isAdmin) ...[
                        const SizedBox(width: 12),
                        FilledButton.icon(
                          onPressed: () => _showAddSubProjectDialog(project),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add Sub-Project'),
                        ),
                      ],
                    ],
                  ),
                  if (deadlineRevs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Deadline Revisions: ${deadlineRevs.length} (${stats['extension_days'] ?? 0}d net variance)',
                      style: TextStyle(fontSize: 12, color: Colors.amber.shade900, fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Secondary View Mode Controls
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<WorkspaceViewMode>(
              segments: const [
                ButtonSegment(value: WorkspaceViewMode.overview, label: Text('Overview')),
                ButtonSegment(value: WorkspaceViewMode.list, label: Text('List')),
                ButtonSegment(value: WorkspaceViewMode.kanban, label: Text('Kanban')),
                ButtonSegment(value: WorkspaceViewMode.gantt, label: Text('Gantt')),
                ButtonSegment(value: WorkspaceViewMode.timeline, label: Text('Timeline')),
              ],
              selected: {_viewMode},
              onSelectionChanged: (s) => setState(() => _viewMode = s.first),
            ),
          ),
          const SizedBox(height: 14),

          if (_viewMode == WorkspaceViewMode.gantt)
            GanttChartWidget(
              project: project,
              onModuleTap: (mod, sub) => ModuleDetailSheet.show(
                context,
                project: project,
                subProject: sub,
                module: mod,
              ),
            )
          else if (_viewMode == WorkspaceViewMode.kanban)
            _buildKanbanView(project, subProjects)
          else if (_viewMode == WorkspaceViewMode.timeline)
            _buildActivityTimeline(project, subProjects)
          else
            _buildSubProjectsWorkspace(project, subProjects, isAdmin),
        ],
      ),
    );
  }

  Widget _buildSubProjectsWorkspace(
    Map<String, dynamic> project,
    List<Map<String, dynamic>> subProjects,
    bool isAdmin,
  ) {
    if (subProjects.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Center(
            child: Text(
              isAdmin
                  ? 'No sub-projects yet. Click "Add Sub-Project" to define custom workstreams and assign employees.'
                  : 'No sub-projects assigned to you in this project.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Column(
      children: subProjects.map((sub) {
        final subStats = Map<String, dynamic>.from(sub['stats'] as Map? ?? {});
        final assignee = sub['primaryAssignee'] as Map<String, dynamic>?;
        final modules = (sub['modules'] as List<dynamic>? ?? [])
            .map((m) => Map<String, dynamic>.from(m as Map))
            .toList();
        final parentDeadline =
            DateTime.tryParse(project['current_deadline'].toString()) ?? DateTime(2035);

        return Card(
          elevation: 1,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ExpansionTile(
            initiallyExpanded: true,
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    sub['name']?.toString() ?? '',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                AppTheme.statusBadge(subStats['health']?.toString() ?? 'ON_TRACK', compact: true),
              ],
            ),
            subtitle: Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                Text('Owner: ${assignee?['name'] ?? '-'}', style: const TextStyle(fontSize: 12)),
                Text('Progress: ${subStats['progress_percent'] ?? 0}%', style: const TextStyle(fontSize: 12)),
                Text(
                  'Modules: ${subStats['completed_modules'] ?? 0}/${subStats['total_modules'] ?? 0} (Blocked: ${subStats['blocked_modules'] ?? 0})',
                  style: const TextStyle(fontSize: 12),
                ),
                Text('Due: ${_fmtDate(sub['current_deadline'])}', style: const TextStyle(fontSize: 12)),
              ],
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if ((sub['description'] ?? '').toString().isNotEmpty) ...[
                      Text(sub['description'].toString(), style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
                      const SizedBox(height: 8),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => _showAddModuleDialog(sub),
                          icon: const Icon(Icons.add_task, size: 16),
                          label: const Text('Add Module'),
                        ),
                        if (isAdmin)
                          OutlinedButton.icon(
                            onPressed: () {
                              final curr = DateTime.tryParse(sub['current_deadline'].toString()) ?? DateTime.now();
                              _showReviseDeadlineDialog(
                                title: 'Revise Sub-Project Deadline',
                                currentDeadline: curr,
                                maxDeadline: parentDeadline,
                                onSubmit: (d, reason) => context
                                    .read<ProjectsProvider>()
                                    .reviseSubProjectDeadline(
                                      widget.projectId,
                                      sub['id'].toString(),
                                      d.toIso8601String(),
                                      reason,
                                    ),
                              );
                            },
                            icon: const Icon(Icons.edit_calendar, size: 16),
                            label: const Text('Revise Deadline'),
                          )
                        else
                          OutlinedButton.icon(
                            onPressed: () => _showExtensionRequestDialog(sub),
                            icon: const Icon(Icons.more_time, size: 16),
                            label: const Text('Request Extension'),
                          ),
                      ],
                    ),
                    const Divider(height: 18),
                    if (modules.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('No modules planned yet. Click "Add Module" to break down this sub-project.'),
                      )
                    else
                      ...modules.map((mod) {
                        final status = mod['status']?.toString() ?? 'PLANNED';
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          onTap: () => ModuleDetailSheet.show(
                            context,
                            project: project,
                            subProject: sub,
                            module: mod,
                          ),
                          leading: Icon(
                            status == 'COMPLETED' ? Icons.check_circle : Icons.radio_button_checked,
                            color: AppTheme.statusColor(status),
                          ),
                          title: Text(
                            mod['name']?.toString() ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                          ),
                          subtitle: Text(
                            '${_fmtDate(mod['planned_start_date'])} → ${_fmtDate(mod['planned_end_date'])} • ${mod['progress_percent'] ?? 0}% • ${mod['priority']}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (mod['is_overdue'] == true) ...[
                                AppTheme.statusBadge('OVERDUE', compact: true),
                                const SizedBox(width: 4),
                              ],
                              AppTheme.statusBadge(status, compact: true),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildKanbanView(
    Map<String, dynamic> project,
    List<Map<String, dynamic>> subProjects,
  ) {
    const columns = ['PLANNED', 'IN_PROGRESS', 'BLOCKED', 'UNDER_REVIEW', 'COMPLETED'];
    final allModules = <Map<String, dynamic>>[];
    for (final s in subProjects) {
      for (final m in (s['modules'] as List<dynamic>? ?? [])) {
        allModules.add({'mod': Map<String, dynamic>.from(m as Map), 'sub': s});
      }
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: columns.map((col) {
          final items = allModules.where((e) => e['mod']['status'] == col).toList();
          return Container(
            width: 280,
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppTheme.statusBadge(col),
                    const Spacer(),
                    Badge(label: Text('${items.length}')),
                  ],
                ),
                const Divider(height: 16),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: Text('No modules', style: TextStyle(fontSize: 12, color: Colors.grey))),
                  )
                else
                  ...items.map((item) {
                    final mod = item['mod'] as Map<String, dynamic>;
                    final sub = item['sub'] as Map<String, dynamic>;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () => ModuleDetailSheet.show(
                          context,
                          project: project,
                          subProject: sub,
                          module: mod,
                        ),
                        title: Text(mod['name']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        subtitle: Text('${sub['name']} • ${mod['progress_percent'] ?? 0}%', style: const TextStyle(fontSize: 11)),
                      ),
                    );
                  }),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildActivityTimeline(
    Map<String, dynamic> project,
    List<Map<String, dynamic>> subProjects,
  ) {
    final events = <Map<String, dynamic>>[];
    for (final rev in (project['deadlineRevisions'] as List<dynamic>? ?? [])) {
      events.add({
        'date': rev['created_at'],
        'title': 'Parent Deadline Revised (${rev['extension_days']}d)',
        'subtitle': '${rev['reason']} — by ${rev['revisedBy']?['name'] ?? 'Admin'}',
        'icon': Icons.calendar_month,
      });
    }
    for (final sub in subProjects) {
      for (final m in (sub['modules'] as List<dynamic>? ?? [])) {
        for (final n in (m['notes'] as List<dynamic>? ?? [])) {
          events.add({
            'date': n['created_at'],
            'title': 'Note on ${m['name']}',
            'subtitle': '${n['note']} — ${n['author_name']}',
            'icon': Icons.chat_bubble_outline,
          });
        }
        for (final sr in (m['scheduleRevisions'] as List<dynamic>? ?? [])) {
          events.add({
            'date': sr['created_at'],
            'title': 'Schedule Shifted: ${m['name']}',
            'subtitle': '${sr['reason']} (${sr['changed_by_name']})',
            'icon': Icons.history,
          });
        }
      }
    }
    events.sort((a, b) => (b['date'] ?? '').toString().compareTo((a['date'] ?? '').toString()));

    if (events.isEmpty) {
      return const Card(
        child: Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No timeline activity yet.'))),
      );
    }

    return Card(
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: events.length,
        separatorBuilder: (c, i) => const Divider(height: 1),
        itemBuilder: (c, idx) {
          final e = events[idx];
          return ListTile(
            leading: Icon(e['icon'] as IconData),
            title: Text(e['title']?.toString() ?? ''),
            subtitle: Text(e['subtitle']?.toString() ?? ''),
            trailing: Text(_fmtDate(e['date']), style: const TextStyle(fontSize: 11)),
          );
        },
      ),
    );
  }

  Widget _buildAttendanceContributionsTab(Map<String, dynamic> project, bool isAdmin) {
    final pp = context.watch<ProjectsProvider>();
    final contribs = pp.projectContributions;
    final subProjects = (project['subProjects'] as List<dynamic>? ?? []);
    final allUsers = context.watch<AdminProvider>().allUsers;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (isAdmin)
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String?>(
                  initialValue: _contribEmployeeFilter,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Filter Employee', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('All Employees')),
                    ...allUsers.map((u) => DropdownMenuItem<String?>(value: u.id, child: Text(u.name))),
                  ],
                  onChanged: (v) {
                    setState(() => _contribEmployeeFilter = v);
                    pp.fetchProjectContributions(
                      widget.projectId,
                      employeeId: _contribEmployeeFilter,
                      subProjectId: _contribSubFilter,
                    );
                  },
                ),
              ),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String?>(
                initialValue: _contribSubFilter,
                isDense: true,
                decoration: const InputDecoration(labelText: 'Filter Sub-Project', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('All Sub-Projects')),
                  ...subProjects.map((s) => DropdownMenuItem<String?>(
                        value: s['id']?.toString(),
                        child: Text(s['name']?.toString() ?? ''),
                      )),
                ],
                onChanged: (v) {
                  setState(() => _contribSubFilter = v);
                  pp.fetchProjectContributions(
                    widget.projectId,
                    employeeId: _contribEmployeeFilter,
                    subProjectId: _contribSubFilter,
                  );
                },
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: () async {
                final ok = await DailyContributionSheet.show(context, projectId: widget.projectId);
                if (ok == true) {
                  pp.fetchProjectContributions(widget.projectId);
                  pp.fetchWorkspace(widget.projectId);
                }
              },
              icon: const Icon(Icons.add_chart, size: 18),
              label: const Text('Log Contribution'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (contribs.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: Text('No attendance-linked work contributions recorded for this project yet.')),
            ),
          )
        else
          ...contribs.map((c) {
            final u = c['user'] as Map<String, dynamic>?;
            final mod = c['module'] as Map<String, dynamic>?;
            final sub = c['subProject'] as Map<String, dynamic>?;
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: CircleAvatar(
                  child: Text((u?['name']?.toString() ?? 'U')[0].toUpperCase()),
                ),
                title: Text(
                  '${u?['name'] ?? 'Employee'} • ${sub?['name'] ?? 'General'} / ${mod?['name'] ?? c['work_category']}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    Text(c['work_performed']?.toString() ?? ''),
                    const SizedBox(height: 4),
                    Text(
                      'Date: ${c['contribution_date']} • Progress: ${c['previous_progress']}% → ${c['updated_progress']}% • Hours: ${c['time_spent_hours'] ?? 0}',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                    ),
                    if ((c['blockers_notes'] ?? '').toString().isNotEmpty)
                      Text(
                        'Blocker: ${c['blockers_notes']}',
                        style: TextStyle(fontSize: 11, color: Colors.red.shade700, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildProjectOrdersTab(Map<String, dynamic> project) {
    final proc = context.watch<ProcurementProvider>();
    final fin = proc.projectFinancials;
    final orders = proc.orders.where((o) {
      final allocs = o['allocations'] as List<dynamic>? ?? [];
      return allocs.any((a) => a['project_id'] == widget.projectId);
    }).toList();
    final subBreakdown = (fin?['sub_project_breakdown'] as List<dynamic>? ?? []);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (fin != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Project Expenditure Summary', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    children: [
                      Chip(label: Text('Net Expenditure: ${ProcurementProvider.formatInr(fin['net_expenditure_paise'])}')),
                      Chip(label: Text('Procurement: ${ProcurementProvider.formatInr(fin['total_procurement_paise'])}')),
                      Chip(label: Text('Paid: ${ProcurementProvider.formatInr(fin['paid_procurement_paise'])}')),
                      Chip(label: Text('Non-Order Expenses: ${ProcurementProvider.formatInr(fin['approved_non_procurement_paise'])}')),
                      Chip(label: Text('Reimbursements Payable: ${ProcurementProvider.formatInr(fin['reimbursements_payable_paise'])}')),
                    ],
                  ),
                  if (subBreakdown.isNotEmpty) ...[
                    const Divider(height: 20),
                    const Text('Sub-Project Expenditure Roll-Up', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: subBreakdown.map((s) => Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text('${s['name']}: ${ProcurementProvider.formatInr(s['expenditure_paise'])}'),
                          )).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Project Orders (${orders.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            FilledButton.icon(
              onPressed: () async {
                final created = await CreateOrderSheet.show(context, projectId: widget.projectId);
                if (created != null && mounted) {
                  proc.fetchOrders(projectId: widget.projectId);
                  proc.fetchProjectFinancials(widget.projectId);
                }
              },
              icon: const Icon(Icons.add_shopping_cart, size: 18),
              label: const Text('New Project Order'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (orders.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No procurement orders linked to this project yet.')),
            ),
          )
        else
          ...orders.map((o) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => OrderDetailScreen(
                        orderId: o['id'].toString(),
                        initialTitle: o['title'].toString(),
                      ),
                    ),
                  ),
                  title: Text('${o['title']} (${o['order_code']})', style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${o['supplier_name']} • ETA: ${_fmtDate(o['current_eta'])}'),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(ProcurementProvider.formatInr(o['total_paise']), style: const TextStyle(fontWeight: FontWeight.bold)),
                      AppTheme.statusBadge(o['delivery_health']?.toString() ?? 'ON_TRACK', compact: true),
                    ],
                  ),
                ),
              )),
      ],
    );
  }
}
