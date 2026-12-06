import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';
import '../../providers/projects_provider.dart';
import '../../widgets/vasp_app_bar.dart';

class ProjectTrackerScreen extends StatefulWidget {
  final String projectId;
  final String initialTitle;

  const ProjectTrackerScreen({
    super.key,
    required this.projectId,
    required this.initialTitle,
  });

  @override
  State<ProjectTrackerScreen> createState() => _ProjectTrackerScreenState();
}

class _ProjectTrackerScreenState extends State<ProjectTrackerScreen> {
  String _selectedWorkstream = 'ALL';
  bool _kanbanView = true;

  static const _stages = ['BACKLOG', 'IN_PROGRESS', 'REVIEW', 'DONE'];
  static const _stageLabels = {
    'BACKLOG': 'Backlog',
    'IN_PROGRESS': 'In Progress',
    'REVIEW': 'Review',
    'DONE': 'Done',
  };
  static const _workstreams = [
    'ALL',
    'FIRMWARE',
    'HARDWARE',
    'BACKEND',
    'FRONTEND',
    'CLOUD_IOT',
    'TESTING',
    'GENERAL',
  ];
  static const _priorities = ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL'];
  static const _statuses = ['PLANNING', 'IN_PROGRESS', 'ON_HOLD', 'COMPLETED'];
  static const _memberRoles = [
    'LEAD',
    'IOT_ENGINEER',
    'SOFTWARE_DEV',
    'QA',
    'MEMBER',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ProjectsProvider>().fetchProjectDetail(widget.projectId);
      final adminProvider = context.read<AdminProvider>();
      if (adminProvider.allUsers.isEmpty) {
        adminProvider.fetchUsers();
      }
    });
  }

  Color _priorityColor(String priority) {
    switch (priority) {
      case 'CRITICAL':
        return Colors.red.shade700;
      case 'HIGH':
        return Colors.deepOrange.shade600;
      case 'MEDIUM':
        return Colors.blue.shade700;
      default:
        return Colors.grey.shade600;
    }
  }

  Color _stageColor(String stage) {
    switch (stage) {
      case 'DONE':
        return Colors.green.shade700;
      case 'REVIEW':
        return Colors.purple.shade700;
      case 'IN_PROGRESS':
        return Colors.blue.shade700;
      default:
        return Colors.blueGrey.shade600;
    }
  }

  String _formatDate(dynamic iso) {
    if (iso == null) return 'No due date';
    try {
      return DateFormat('dd MMM yyyy').format(DateTime.parse(iso.toString()).toLocal());
    } catch (_) {
      return 'No due date';
    }
  }

  Future<void> _showTeamDialog(Map<String, dynamic> project) async {
    final allUsers = context.read<AdminProvider>().allUsers;
    final currentMembers = (project['members'] as List<dynamic>? ?? [])
        .map((m) => Map<String, dynamic>.from(m as Map))
        .toList();

    final selectedRoles = <String, String>{};
    for (final m in currentMembers) {
      final uid = m['user_id']?.toString();
      if (uid != null) {
        selectedRoles[uid] = m['role']?.toString() ?? 'MEMBER';
      }
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Assign Project Team'),
          content: SizedBox(
            width: 460,
            height: 380,
            child: allUsers.isEmpty
                ? const Center(child: Text('No users available.'))
                : ListView.separated(
                    itemCount: allUsers.length,
                    separatorBuilder: (c, i) => const Divider(height: 1),
                    itemBuilder: (c, idx) {
                      final u = allUsers[idx];
                      final isSelected = selectedRoles.containsKey(u.id);
                      return CheckboxListTile(
                        value: isSelected,
                        onChanged: (val) {
                          setDialogState(() {
                            if (val == true) {
                              selectedRoles[u.id] = 'MEMBER';
                            } else {
                              selectedRoles.remove(u.id);
                            }
                          });
                        },
                        title: Text(u.name),
                        subtitle: Text('${u.email} • ${u.role}'),
                        secondary: isSelected
                            ? DropdownButton<String>(
                                value: selectedRoles[u.id],
                                isDense: true,
                                items: _memberRoles
                                    .map((r) => DropdownMenuItem(
                                          value: r,
                                          child: Text(r, style: const TextStyle(fontSize: 12)),
                                        ))
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setDialogState(() => selectedRoles[u.id] = val);
                                  }
                                },
                              )
                            : null,
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final payload = selectedRoles.entries
                    .map((e) => {'user_id': e.key, 'role': e.value})
                    .toList();
                final ok = await context
                    .read<ProjectsProvider>()
                    .setProjectMembers(widget.projectId, payload);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted && !ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Failed to update project team.')),
                  );
                }
              },
              child: const Text('Save Team'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showTaskDialog(
    Map<String, dynamic> project, {
    Map<String, dynamic>? existingTask,
  }) async {
    final titleCtrl = TextEditingController(text: existingTask?['title'] ?? '');
    final descCtrl = TextEditingController(text: existingTask?['description'] ?? '');
    String stage = existingTask?['stage'] ?? 'BACKLOG';
    String priority = existingTask?['priority'] ?? 'MEDIUM';
    String workstream = existingTask?['workstream'] ?? 'GENERAL';
    String? assigneeId = existingTask?['assignee_id'];
    DateTime? dueDate = existingTask?['due_date'] != null
        ? DateTime.tryParse(existingTask!['due_date'].toString())
        : null;

    final members = (project['members'] as List<dynamic>? ?? [])
        .map((m) => Map<String, dynamic>.from(m as Map))
        .toList();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existingTask == null ? 'New Tracker Task' : 'Edit Task'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Task Title *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Description / Acceptance Notes',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: stage,
                          decoration: const InputDecoration(
                            labelText: 'Stage',
                            border: OutlineInputBorder(),
                          ),
                          items: _stages
                              .map((s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(_stageLabels[s] ?? s),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setDialogState(() => stage = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: priority,
                          decoration: const InputDecoration(
                            labelText: 'Priority',
                            border: OutlineInputBorder(),
                          ),
                          items: _priorities
                              .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setDialogState(() => priority = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: workstream,
                    decoration: const InputDecoration(
                      labelText: 'Workstream (IoT / Software)',
                      border: OutlineInputBorder(),
                    ),
                    items: _workstreams
                        .where((w) => w != 'ALL')
                        .map((w) => DropdownMenuItem(value: w, child: Text(w)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDialogState(() => workstream = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: assigneeId,
                    decoration: const InputDecoration(
                      labelText: 'Assignee',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Unassigned'),
                      ),
                      ...members.map((m) {
                        final u = m['user'] as Map<String, dynamic>?;
                        return DropdownMenuItem<String?>(
                          value: m['user_id']?.toString(),
                          child: Text('${u?['name'] ?? 'Member'} (${m['role']})'),
                        );
                      }),
                    ],
                    onChanged: (v) => setDialogState(() => assigneeId = v),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: dueDate ?? DateTime.now().add(const Duration(days: 7)),
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setDialogState(() => dueDate = picked);
                            }
                          },
                          icon: const Icon(Icons.event, size: 18),
                          label: Text(
                            dueDate == null
                                ? 'Set Due Date'
                                : DateFormat('dd MMM yyyy').format(dueDate!),
                          ),
                        ),
                      ),
                      if (dueDate != null)
                        IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setDialogState(() => dueDate = null),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                final payload = {
                  'title': titleCtrl.text.trim(),
                  'description': descCtrl.text.trim(),
                  'stage': stage,
                  'priority': priority,
                  'workstream': workstream,
                  'assignee_id': assigneeId,
                  'due_date': dueDate?.toIso8601String(),
                };
                final provider = context.read<ProjectsProvider>();
                final ok = existingTask == null
                    ? await provider.createTask(widget.projectId, payload)
                    : await provider.updateTask(
                        widget.projectId,
                        existingTask['id'].toString(),
                        payload,
                      );
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted && !ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Failed to save task.')),
                  );
                }
              },
              child: Text(existingTask == null ? 'Create Task' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskCard(Map<String, dynamic> project, Map<String, dynamic> task) {
    final stage = task['stage']?.toString() ?? 'BACKLOG';
    final priority = task['priority']?.toString() ?? 'MEDIUM';
    final workstream = task['workstream']?.toString() ?? 'GENERAL';
    final assignee = task['assignee'] as Map<String, dynamic>?;
    final currentIdx = _stages.indexOf(stage);

    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _priorityColor(priority).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    priority,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: _priorityColor(priority),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    workstream,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.indigo.shade700,
                    ),
                  ),
                ),
                const Spacer(),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  onSelected: (action) async {
                    if (action == 'EDIT') {
                      _showTaskDialog(project, existingTask: task);
                    } else if (action == 'DELETE') {
                      await context
                          .read<ProjectsProvider>()
                          .deleteTask(widget.projectId, task['id'].toString());
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'EDIT', child: Text('Edit Task')),
                    PopupMenuItem(value: 'DELETE', child: Text('Delete Task')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              task['title']?.toString() ?? '',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            if ((task['description'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                task['description'].toString(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.person_outline, size: 14, color: Colors.grey.shade600),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    assignee?['name']?.toString() ?? 'Unassigned',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                  ),
                ),
                if (task['due_date'] != null) ...[
                  Icon(Icons.schedule, size: 13, color: Colors.grey.shade600),
                  const SizedBox(width: 3),
                  Text(
                    _formatDate(task['due_date']),
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (currentIdx > 0)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () {
                      context.read<ProjectsProvider>().updateTask(
                            widget.projectId,
                            task['id'].toString(),
                            {'stage': _stages[currentIdx - 1]},
                          );
                    },
                    icon: const Icon(Icons.arrow_back, size: 14),
                    label: Text(
                      _stageLabels[_stages[currentIdx - 1]] ?? '',
                      style: const TextStyle(fontSize: 11),
                    ),
                  )
                else
                  const SizedBox.shrink(),
                if (currentIdx < _stages.length - 1)
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () {
                      context.read<ProjectsProvider>().updateTask(
                            widget.projectId,
                            task['id'].toString(),
                            {'stage': _stages[currentIdx + 1]},
                          );
                    },
                    icon: const Icon(Icons.arrow_forward, size: 14),
                    label: Text(
                      _stageLabels[_stages[currentIdx + 1]] ?? '',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectsProvider>();
    final project = provider.activeProject;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: VaspAppBar(
        title: project?['name']?.toString() ?? widget.initialTitle,
        subtitle: 'Project Tracker • VASP Systemic Pvt. Ltd.',
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () => provider.fetchProjectDetail(widget.projectId),
          ),
        ],
      ),
      floatingActionButton: project == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _showTaskDialog(project),
              icon: const Icon(Icons.add_task),
              label: const Text('Add Task'),
            ),
      body: provider.isDetailLoading && project == null
          ? const Center(child: CircularProgressIndicator())
          : project == null
              ? const Center(child: Text('Project not found.'))
              : _buildBody(project, theme, colorScheme),
    );
  }

  Widget _buildBody(
    Map<String, dynamic> project,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final stats = Map<String, dynamic>.from(project['stats'] as Map? ?? {});
    final members = (project['members'] as List<dynamic>? ?? [])
        .map((m) => Map<String, dynamic>.from(m as Map))
        .toList();
    final allTasks = (project['tasks'] as List<dynamic>? ?? [])
        .map((t) => Map<String, dynamic>.from(t as Map))
        .toList();
    final filteredTasks = _selectedWorkstream == 'ALL'
        ? allTasks
        : allTasks.where((t) => t['workstream'] == _selectedWorkstream).toList();
    final progress = (stats['progress_percent'] as num?)?.toDouble() ?? 0.0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Project Summary & Team Header Card
          Card(
            elevation: 1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(
                        avatar: Icon(
                          project['category'] == 'IOT'
                              ? Icons.memory
                              : project['category'] == 'HYBRID'
                                  ? Icons.hub
                                  : Icons.code,
                          size: 16,
                        ),
                        label: Text(project['category']?.toString() ?? 'SOFTWARE'),
                      ),
                      Chip(
                        label: Text('Priority: ${project['priority'] ?? 'MEDIUM'}'),
                      ),
                      if ((project['client_name'] ?? '').toString().isNotEmpty)
                        Chip(
                          avatar: const Icon(Icons.business, size: 16),
                          label: Text(project['client_name'].toString()),
                        ),
                      Chip(
                        avatar: const Icon(Icons.event, size: 16),
                        label: Text('Due: ${_formatDate(project['due_date'])}'),
                      ),
                      DropdownButton<String>(
                        value: _statuses.contains(project['status'])
                            ? project['status'].toString()
                            : 'PLANNING',
                        items: _statuses
                            .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            context
                                .read<ProjectsProvider>()
                                .updateProject(widget.projectId, {'status': val});
                          }
                        },
                      ),
                    ],
                  ),
                  if ((project['description'] ?? '').toString().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      project['description'].toString(),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Overall Progress: ${progress.toInt()}% (${stats['done'] ?? 0}/${stats['total'] ?? 0} tasks done)',
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: progress / 100.0,
                                minHeight: 8,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      OutlinedButton.icon(
                        onPressed: () => _showTeamDialog(project),
                        icon: const Icon(Icons.group_add, size: 18),
                        label: Text('Team (${members.length})'),
                      ),
                    ],
                  ),
                  if (members.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: members.map((m) {
                        final u = m['user'] as Map<String, dynamic>?;
                        final name = u?['name']?.toString() ?? 'Member';
                        return Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: CircleAvatar(
                            child: Text(
                              name.isNotEmpty ? name[0].toUpperCase() : '?',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                          label: Text('$name • ${m['role']}'),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Workstream Filters & Board/List Toggle
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _workstreams.map((w) {
                      final selected = _selectedWorkstream == w;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(w),
                          selected: selected,
                          onSelected: (_) => setState(() => _selectedWorkstream = w),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, icon: Icon(Icons.view_kanban, size: 18), label: Text('Board')),
                  ButtonSegment(value: false, icon: Icon(Icons.view_list, size: 18), label: Text('List')),
                ],
                selected: {_kanbanView},
                onSelectionChanged: (s) => setState(() => _kanbanView = s.first),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (_kanbanView)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _stages.map((stage) {
                  final stageTasks = filteredTasks.where((t) => t['stage'] == stage).toList();
                  return Container(
                    width: 300,
                    margin: const EdgeInsets.only(right: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: _stageColor(stage),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _stageLabels[stage] ?? stage,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            const Spacer(),
                            Badge(label: Text('${stageTasks.length}')),
                          ],
                        ),
                        const Divider(height: 18),
                        if (stageTasks.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Center(
                              child: Text(
                                'No tasks',
                                style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                              ),
                            ),
                          )
                        else
                          ...stageTasks.map((t) => _buildTaskCard(project, t)),
                      ],
                    ),
                  );
                }).toList(),
              ),
            )
          else if (filteredTasks.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('No tasks yet. Click "Add Task" to start tracking.')),
              ),
            )
          else
            Column(
              children: filteredTasks.map((t) => _buildTaskCard(project, t)).toList(),
            ),
          const SizedBox(height: 72),
        ],
      ),
    );
  }
}
