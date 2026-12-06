import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/projects_provider.dart';
import '../../theme/app_theme.dart';
import '../projects/project_workspace_screen.dart';

class ProjectsDashboardScreen extends StatefulWidget {
  const ProjectsDashboardScreen({super.key});

  @override
  State<ProjectsDashboardScreen> createState() => _ProjectsDashboardScreenState();
}

class _ProjectsDashboardScreenState extends State<ProjectsDashboardScreen> {
  String _statusFilter = 'ALL';
  bool _includeArchived = false;
  bool _isGridView = true;
  String _searchQuery = '';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ProjectsProvider>().fetchProjects();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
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

  Future<void> _showCreateParentProjectModal() async {
    final nameCtrl = TextEditingController();
    final clientCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    DateTime? dueDate;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Create Parent Project'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Project Name *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: clientCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Client *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Description *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: dueDate ?? DateTime.now().add(const Duration(days: 30)),
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) setD(() => dueDate = picked);
                      },
                      icon: const Icon(Icons.event),
                      label: Text(
                        dueDate == null
                            ? 'Select Due Date *'
                            : 'Due Date: ${DateFormat('dd MMM yyyy').format(dueDate!)}',
                      ),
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
                if (nameCtrl.text.trim().isEmpty ||
                    clientCtrl.text.trim().isEmpty ||
                    descCtrl.text.trim().isEmpty ||
                    dueDate == null) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('All 4 fields are mandatory.')),
                  );
                  return;
                }
                final pp = context.read<ProjectsProvider>();
                final ok = await pp.createParentProject({
                  'name': nameCtrl.text.trim(),
                  'client_name': clientCtrl.text.trim(),
                  'description': descCtrl.text.trim(),
                  'due_date': dueDate!.toIso8601String(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted && !ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(pp.errorMessage ?? 'Failed to create project.')),
                  );
                }
              },
              child: const Text('Create Project'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pp = context.watch<ProjectsProvider>();
    final projects = pp.projects.where((p) {
      if (_statusFilter != 'ALL' && p['status'] != _statusFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final name = (p['name'] ?? '').toString().toLowerCase();
        final client = (p['client_name'] ?? '').toString().toLowerCase();
        final code = (p['project_code'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !client.contains(q) && !code.contains(q)) return false;
      }
      return true;
    }).toList();

    final isWide = MediaQuery.of(context).size.width >= 750;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreateParentProjectModal,
        icon: const Icon(Icons.add),
        label: const Text('Create Project'),
      ),
      body: RefreshIndicator(
        onRefresh: () => pp.fetchProjects(includeArchived: _includeArchived),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Responsive Filter & View Controls (no mobile overflow)
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: isWide ? 280 : double.infinity,
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Search project, client, or code...',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  ),
                ),
                DropdownButton<String>(
                  value: _statusFilter,
                  items: const [
                    DropdownMenuItem(value: 'ALL', child: Text('All Statuses')),
                    DropdownMenuItem(value: 'NOT_STARTED', child: Text('Not Started')),
                    DropdownMenuItem(value: 'IN_PROGRESS', child: Text('In Progress')),
                    DropdownMenuItem(value: 'ON_HOLD', child: Text('On Hold')),
                    DropdownMenuItem(value: 'COMPLETED', child: Text('Completed')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _statusFilter = v);
                  },
                ),
                FilterChip(
                  label: const Text('Archived'),
                  selected: _includeArchived,
                  onSelected: (v) {
                    setState(() => _includeArchived = v);
                    pp.fetchProjects(includeArchived: v);
                  },
                ),
                if (isWide)
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, icon: Icon(Icons.grid_view, size: 16), label: Text('Grid')),
                      ButtonSegment(value: false, icon: Icon(Icons.table_rows, size: 16), label: Text('Table')),
                    ],
                    selected: {_isGridView},
                    onSelectionChanged: (s) => setState(() => _isGridView = s.first),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            if (pp.isLoading && pp.projects.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (projects.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(Icons.folder_open_outlined, size: 48, color: Colors.grey.shade400),
                        const SizedBox(height: 12),
                        const Text('No projects found. Click "Create Project" to start.'),
                      ],
                    ),
                  ),
                ),
              )
            else if (isWide && !_isGridView)
              Card(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: const [
                      DataColumn(label: Text('Code')),
                      DataColumn(label: Text('Project')),
                      DataColumn(label: Text('Client')),
                      DataColumn(label: Text('Status')),
                      DataColumn(label: Text('Health')),
                      DataColumn(label: Text('Progress')),
                      DataColumn(label: Text('Deadline')),
                    ],
                    rows: projects.map((p) {
                      final stats = p['stats'] as Map<String, dynamic>? ?? {};
                      return DataRow(
                        onSelectChanged: (_) => _openWorkspace(p),
                        cells: [
                          DataCell(Text(p['project_code']?.toString() ?? '')),
                          DataCell(Text(p['name']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.bold))),
                          DataCell(Text(p['client_name']?.toString() ?? '')),
                          DataCell(AppTheme.statusBadge(p['status']?.toString() ?? 'NOT_STARTED', compact: true)),
                          DataCell(AppTheme.statusBadge(stats['health']?.toString() ?? 'ON_TRACK', compact: true)),
                          DataCell(Text('${stats['progress_percent'] ?? 0}%')),
                          DataCell(Text(_fmtDate(p['current_deadline']))),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 1000
                      ? 3
                      : constraints.maxWidth >= 650
                          ? 2
                          : 1;
                  if (cols == 1) {
                    return Column(
                      children: projects.map((p) => _buildProjectCard(p)).toList(),
                    );
                  }
                  final itemWidth = (constraints.maxWidth - (cols - 1) * 12) / cols;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: projects
                        .map((p) => SizedBox(width: itemWidth, child: _buildProjectCard(p)))
                        .toList(),
                  );
                },
              ),
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }

  void _openWorkspace(Map<String, dynamic> p) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProjectWorkspaceScreen(
          projectId: p['id'].toString(),
          initialTitle: p['name'].toString(),
        ),
      ),
    );
  }

  Widget _buildProjectCard(Map<String, dynamic> p) {
    final stats = Map<String, dynamic>.from(p['stats'] as Map? ?? {});
    final progress = (stats['progress_percent'] as num?)?.toDouble() ?? 0.0;
    final health = stats['health']?.toString() ?? 'ON_TRACK';
    final status = p['status']?.toString() ?? 'NOT_STARTED';

    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openWorkspace(p),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p['project_code']?.toString() ?? '',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.grey.shade600),
                    ),
                  ),
                  AppTheme.statusBadge(health, compact: true),
                  const SizedBox(width: 6),
                  AppTheme.statusBadge(status, compact: true),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                p['name']?.toString() ?? '',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 2),
              Text(
                p['client_name']?.toString() ?? '',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: progress / 100.0, minHeight: 7),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    '${progress.toInt()}% • ${stats['sub_project_count'] ?? 0} sub-projects • ${stats['completed_modules'] ?? 0}/${stats['total_modules'] ?? 0} modules',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Deadline: ${_fmtDate(p['current_deadline'])}',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                  const Text(
                    'Open Workspace →',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.brandAccent),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
