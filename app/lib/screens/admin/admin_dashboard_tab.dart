import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/projects_provider.dart';
import '../../providers/workforce_provider.dart';
import '../../theme/app_theme.dart';
import '../projects/project_workspace_screen.dart';

class AdminDashboardTab extends StatefulWidget {
  const AdminDashboardTab({super.key});

  @override
  State<AdminDashboardTab> createState() => _AdminDashboardTabState();
}

class _AdminDashboardTabState extends State<AdminDashboardTab> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshAll();
    });
  }

  Future<void> _refreshAll() async {
    final pp = context.read<ProjectsProvider>();
    final wp = context.read<WorkforceProvider>();
    await Future.wait([
      pp.fetchAdminDashboardOverview(),
      pp.fetchExtensionRequests(),
      pp.fetchAuditLogs(),
      wp.fetchExceptions(),
    ]);
  }

  Future<void> _reviewDialog({
    required String title,
    required bool approved,
    required Future<bool> Function(String reason) onConfirm,
  }) async {
    final ctrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Mandatory Reason *',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) return;
              await onConfirm(ctrl.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(approved ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );
  }

  Widget _kpiCard(String label, int value, Color color, IconData icon) {
    return Container(
      width: 165,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$value', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
                Text(label, maxLines: 2, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pp = context.watch<ProjectsProvider>();
    final wp = context.watch<WorkforceProvider>();
    final overview = pp.adminOverview;
    final metrics = Map<String, dynamic>.from(overview?['metrics'] as Map? ?? {});
    final projects = (overview?['projects'] as List<dynamic>? ?? []);
    final recentContribs = (overview?['recent_contributions'] as List<dynamic>? ?? []);
    final pendingExt = pp.extensionRequests.where((e) => e['status'] == 'PENDING').toList();
    final pendingExc = wp.exceptions.where((e) => e['status'] == 'PENDING').toList();
    final auditLogs = pp.auditLogs;

    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Organisational Overview', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _kpiCard('Active Projects', (metrics['active_projects'] ?? 0) as int, AppTheme.brandAccent, Icons.workspaces),
              _kpiCard('Approaching Deadlines', (metrics['approaching_deadlines'] ?? 0) as int, Colors.amber.shade800, Icons.schedule),
              _kpiCard('Overdue Projects', (metrics['overdue_projects'] ?? 0) as int, Colors.red.shade700, Icons.warning_amber),
              _kpiCard('Completed Projects', (metrics['completed_projects'] ?? 0) as int, Colors.green.shade700, Icons.check_circle),
              _kpiCard('Checked In Today', (metrics['checked_in_today'] ?? 0) as int, Colors.teal.shade700, Icons.login),
              _kpiCard('Checked Out Today', (metrics['checked_out_today'] ?? 0) as int, Colors.indigo, Icons.logout),
              _kpiCard('Pending Contributions', (metrics['pending_daily_contributions'] ?? 0) as int, Colors.deepOrange, Icons.pending_actions),
              _kpiCard('Blocked Modules', (metrics['blocked_modules'] ?? 0) as int, Colors.red.shade800, Icons.block),
            ],
          ),
          const SizedBox(height: 20),

          if (pendingExt.isNotEmpty || pendingExc.isNotEmpty) ...[
            const Text('Pending Administrative Approvals', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ...pendingExt.map((req) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.more_time, color: Colors.amber),
                    title: Text('Extension: ${req['subProject']?['name'] ?? req['module']?['name'] ?? ''}'),
                    subtitle: Text(
                      '${req['requestedBy']?['name'] ?? ''} → ${req['requested_deadline'].toString().substring(0, 10)}\nReason: ${req['reason']}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.check_circle, color: Colors.green),
                          onPressed: () => _reviewDialog(
                            title: 'Approve Extension Request',
                            approved: true,
                            onConfirm: (r) => pp.reviewExtensionRequest(req['id'].toString(), true, r),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.cancel, color: Colors.red),
                          onPressed: () => _reviewDialog(
                            title: 'Reject Extension Request',
                            approved: false,
                            onConfirm: (r) => pp.reviewExtensionRequest(req['id'].toString(), false, r),
                          ),
                        ),
                      ],
                    ),
                  ),
                )),
            ...pendingExc.map((exc) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.rule, color: Colors.deepOrange),
                    title: Text('Attendance Exception: ${exc['user']?['name'] ?? ''}'),
                    subtitle: Text('${exc['exception_type']} — ${exc['reason']}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.check_circle, color: Colors.green),
                          onPressed: () => _reviewDialog(
                            title: 'Approve Attendance Exception',
                            approved: true,
                            onConfirm: (r) => wp.reviewException(exc['id'].toString(), true, r),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.cancel, color: Colors.red),
                          onPressed: () => _reviewDialog(
                            title: 'Reject Attendance Exception',
                            approved: false,
                            onConfirm: (r) => wp.reviewException(exc['id'].toString(), false, r),
                          ),
                        ),
                      ],
                    ),
                  ),
                )),
            const SizedBox(height: 16),
          ],

          const Text('Project Health Overview', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (projects.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('No active projects.')))
          else
            ...projects.take(6).map((p) {
              final stats = p['stats'] as Map<String, dynamic>? ?? {};
              return Card(
                child: ListTile(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ProjectWorkspaceScreen(
                        projectId: p['id'].toString(),
                        initialTitle: p['name'].toString(),
                      ),
                    ),
                  ),
                  title: Text(p['name']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${p['client_name']} • ${stats['progress_percent'] ?? 0}% complete'),
                  trailing: AppTheme.statusBadge(stats['health']?.toString() ?? 'ON_TRACK', compact: true),
                ),
              );
            }),
          const SizedBox(height: 16),

          const Text('Recent Employee Contributions', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (recentContribs.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('No recent contributions.')))
          else
            ...recentContribs.take(8).map((c) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.assignment_turned_in_outlined),
                    title: Text('${c['user']?['name'] ?? ''} • ${c['project']?['name'] ?? 'General'}'),
                    subtitle: Text(c['work_performed']?.toString() ?? ''),
                    trailing: Text(c['contribution_date']?.toString() ?? '', style: const TextStyle(fontSize: 11)),
                  ),
                )),
          const SizedBox(height: 16),

          ExpansionTile(
            title: const Text('Historical Audit Trail', style: TextStyle(fontWeight: FontWeight.bold)),
            children: auditLogs.take(20).map((log) {
              String ts = '';
              try {
                ts = DateFormat('dd MMM, hh:mm a')
                    .format(DateTime.parse(log['created_at'].toString()).toLocal());
              } catch (_) {}
              return ListTile(
                dense: true,
                title: Text('${log['action']} (${log['entity_type']})'),
                subtitle: Text('By ${log['performedBy']?['name'] ?? 'System'}${log['reason'] != null ? ' • ${log['reason']}' : ''}'),
                trailing: Text(ts, style: const TextStyle(fontSize: 11)),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
