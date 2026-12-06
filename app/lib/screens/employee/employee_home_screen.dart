import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/employee_provider.dart';
import '../../providers/projects_provider.dart';
import '../../providers/workforce_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/daily_contribution_sheet.dart';
import '../../widgets/notifications_drawer.dart';
import '../../widgets/vasp_app_bar.dart';
import '../auth/login_screen.dart';
import '../orders/orders_dashboard_screen.dart';
import '../projects/project_workspace_screen.dart';
import '../reimbursements/reimbursements_dashboard_screen.dart';

class EmployeeHomeScreen extends StatefulWidget {
  const EmployeeHomeScreen({super.key});

  @override
  State<EmployeeHomeScreen> createState() => _EmployeeHomeScreenState();
}

class _EmployeeHomeScreenState extends State<EmployeeHomeScreen> {
  int _selectedIndex = 0; // 0: Attendance, 1: Projects
  DateTime _selectedMonth = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshAll();
    });
  }

  Future<void> _refreshAll() async {
    final ep = context.read<EmployeeProvider>();
    final wp = context.read<WorkforceProvider>();
    final pp = context.read<ProjectsProvider>();
    await Future.wait([
      ep.fetchEmployeeData(),
      wp.fetchTodaySession(),
      wp.fetchHistory(_selectedMonth.year, _selectedMonth.month),
      wp.fetchContributions(),
      pp.fetchProjects(),
    ]);
  }

  void _handleLogout() async {
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  String _fmtTime(dynamic iso) {
    if (iso == null) return '--';
    try {
      return DateFormat('hh:mm a').format(DateTime.parse(iso.toString()).toLocal());
    } catch (_) {
      return '--';
    }
  }

  String _fmtDuration(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return '${h}h ${m}m';
  }

  Future<void> _handleCheckOut() async {
    final wp = context.read<WorkforceProvider>();
    final ok = await wp.checkOut();
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Checked out successfully!'),
          backgroundColor: Colors.green.shade700,
        ),
      );
      return;
    }

    if (wp.checkoutErrorCode == 'CONTRIBUTION_REQUIRED') {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.assignment_late_outlined, color: Colors.amber),
              SizedBox(width: 8),
              Expanded(child: Text('Daily Contribution Pending')),
            ],
          ),
          content: const Text(
            'Your daily work contribution is pending. Please update your project activities before completing checkout.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later'),
            ),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await DailyContributionSheet.show(context);
              },
              icon: const Icon(Icons.edit_note),
              label: const Text('Update Daily Contribution'),
            ),
          ],
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(wp.errorMessage ?? 'Checkout failed.')),
      );
    }
  }

  Widget _buildStatusBanner(String? status, int? fingerprintId) {
    if (status == 'PENDING') {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.amber.shade100,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Row(
          children: [
            Icon(Icons.hourglass_empty),
            SizedBox(width: 10),
            Expanded(child: Text('Awaiting Admin Approval', style: TextStyle(fontWeight: FontWeight.bold))),
          ],
        ),
      );
    }
    if (status == 'ACCEPTED' && fingerprintId == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.orange.shade100,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Row(
          children: [
            Icon(Icons.fingerprint),
            SizedBox(width: 10),
            Expanded(child: Text('Partially Registered: Awaiting Fingerprint Mapping', style: TextStyle(fontWeight: FontWeight.bold))),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final ep = context.watch<EmployeeProvider>();
    final user = ep.profile;

    return Scaffold(
      appBar: VaspAppBar(
        title: user?.name.isNotEmpty == true ? user!.name : 'Employee Console',
        actions: [
          const NotificationBellButton(),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _handleLogout,
          ),
        ],
      ),
      body: _selectedIndex == 0
          ? _buildAttendanceTab(ep)
          : _selectedIndex == 1
              ? _buildProjectsTab()
              : _selectedIndex == 2
                  ? const OrdersDashboardScreen()
                  : const ReimbursementsDashboardScreen(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check),
            label: 'Attendance',
          ),
          NavigationDestination(
            icon: Icon(Icons.workspaces_outlined),
            selectedIcon: Icon(Icons.workspaces),
            label: 'Projects',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Orders',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Reimbursements',
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceTab(EmployeeProvider ep) {
    final wp = context.watch<WorkforceProvider>();
    final user = ep.profile;
    final session = wp.todaySession;
    final history = wp.history;

    final pct = user?.stats?.percentage ?? 0.0;
    final workingDays = user?.stats?.workingDays ?? 0;
    final presentDays = user?.stats?.presentDays ?? 0;
    final absentDays = user?.stats?.absentDays ?? 0;

    final isCheckedIn = session != null && session['status'] == 'CHECKED_IN';
    final isCheckedOut = session != null && session['status'] == 'CHECKED_OUT';
    final submittedCount = (session?['submitted_count'] ?? 0) as int;
    final checkoutEligible = session?['checkout_eligible'] == true;

    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildStatusBanner(user?.registrationStatus, user?.fingerprintId),

          // Attendance Summary Card
          Card(
            elevation: 1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Attendance Summary', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      Text(
                        '${pct.toStringAsFixed(1)}%',
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.brandAccent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    children: [
                      _statPill('Working Days', '$workingDays', Colors.blueGrey),
                      _statPill('Present', '$presentDays', Colors.green.shade700),
                      _statPill('Absent', '$absentDays', Colors.red.shade700),
                      _statPill('Sessions', '${history.length}', AppTheme.brandAccent),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Today's Attendance Session & Contribution Gate
          Card(
            elevation: 1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text("Today's Work Session", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      ),
                      AppTheme.statusBadge(session?['status']?.toString() ?? 'NOT_STARTED'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (session == null) ...[
                    const Text('You have not checked in yet today.'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => wp.checkIn(),
                      icon: const Icon(Icons.login),
                      label: const Text('Check In Now'),
                    ),
                  ] else ...[
                    Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        Text('Check-in: ${_fmtTime(session['check_in_time'])}'),
                        Text('Check-out: ${_fmtTime(session['check_out_time'])}'),
                        Text('Elapsed: ${_fmtDuration((session['elapsed_minutes'] ?? 0) as int)}'),
                        Text(
                          'Contributions: $submittedCount submitted',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: checkoutEligible ? Colors.green.shade700 : Colors.amber.shade900,
                          ),
                        ),
                      ],
                    ),
                    if (isCheckedIn && !checkoutEligible) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.amber.shade300),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.pending_actions, color: Colors.amber.shade900),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Daily contribution pending. Submit your work update before checkout.',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => DailyContributionSheet.show(context),
                          icon: const Icon(Icons.edit_note),
                          label: const Text('Update Daily Contribution'),
                        ),
                        if (isCheckedIn && !isCheckedOut)
                          FilledButton.icon(
                            onPressed: _handleCheckOut,
                            icon: const Icon(Icons.logout),
                            label: const Text('Check Out'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Monthly Attendance Table
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Monthly Sessions (${DateFormat('MMMM yyyy').format(_selectedMonth)})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () {
                      setState(() {
                        _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month - 1, 1);
                      });
                      wp.fetchHistory(_selectedMonth.year, _selectedMonth.month);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () {
                      setState(() {
                        _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 1);
                      });
                      wp.fetchHistory(_selectedMonth.year, _selectedMonth.month);
                    },
                  ),
                ],
              ),
            ],
          ),
          if (history.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: Text('No attendance sessions recorded for this month.')),
              ),
            )
          else
            ...history.map((s) {
              final contribs = (s['contributions'] as List<dynamic>? ?? []).where((c) => c['is_draft'] != true).toList();
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () {
                    showModalBottomSheet(
                      context: context,
                      builder: (_) => Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Session: ${s['session_date']}',
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Text('Check-in: ${_fmtTime(s['check_in_time'])} • Check-out: ${_fmtTime(s['check_out_time'])}'),
                            const Divider(height: 20),
                            const Text('Linked Contributions:', style: TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            if (contribs.isEmpty)
                              const Text('No submitted contributions for this session.')
                            else
                              ...contribs.map((c) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(c['module']?['name'] ?? c['work_category'] ?? ''),
                                    subtitle: Text(c['work_performed']?.toString() ?? ''),
                                  )),
                          ],
                        ),
                      ),
                    );
                  },
                  title: Text('${s['session_date']} • ${_fmtTime(s['check_in_time'])} → ${_fmtTime(s['check_out_time'])}'),
                  subtitle: Text(
                    'Duration: ${_fmtDuration((s['elapsed_minutes'] ?? 0) as int)} • Contributions: ${contribs.length}',
                  ),
                  trailing: AppTheme.statusBadge(s['status']?.toString() ?? 'CHECKED_IN', compact: true),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildProjectsTab() {
    final pp = context.watch<ProjectsProvider>();
    final projects = pp.projects;

    int activeModules = 0;
    int blockedModules = 0;
    int upcomingDeadlines = 0;
    for (final p in projects) {
      final stats = p['stats'] as Map<String, dynamic>? ?? {};
      blockedModules += (stats['blocked_modules'] ?? 0) as int;
      final total = (stats['total_modules'] ?? 0) as int;
      final done = (stats['completed_modules'] ?? 0) as int;
      activeModules += (total - done).clamp(0, total);
      final days = (stats['days_remaining'] ?? 999) as int;
      if (days <= 7 && p['status'] != 'COMPLETED') upcomingDeadlines++;
    }

    return RefreshIndicator(
      onRefresh: () => pp.fetchProjects(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _statPill('Assigned Projects', '${projects.length}', AppTheme.brandAccent),
              _statPill('Active Modules', '$activeModules', Colors.indigo),
              _statPill('Due Soon', '$upcomingDeadlines', Colors.amber.shade800),
              _statPill('Blocked', '$blockedModules', Colors.red.shade700),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => DailyContributionSheet.show(context),
              icon: const Icon(Icons.edit_note),
              label: const Text("Log Today's Work"),
            ),
          ),
          const SizedBox(height: 16),

          if (pp.isLoading && projects.isEmpty)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
          else if (projects.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text('No sub-projects assigned to you yet. Contact your administrator.'),
                ),
              ),
            )
          else
            ...projects.map((p) {
              final stats = p['stats'] as Map<String, dynamic>? ?? {};
              final subs = (p['subProjects'] as List<dynamic>? ?? []);
              return Card(
                elevation: 1,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ProjectWorkspaceScreen(
                        projectId: p['id'].toString(),
                        initialTitle: p['name'].toString(),
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                p['name']?.toString() ?? '',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                            ),
                            AppTheme.statusBadge(stats['health']?.toString() ?? 'ON_TRACK', compact: true),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${p['client_name']} • Due: ${p['current_deadline'].toString().substring(0, 10)}',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: subs.map((s) {
                            final subStats = s['stats'] as Map<String, dynamic>? ?? {};
                            return Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text('${s['name']} (${subStats['progress_percent'] ?? 0}%)', style: const TextStyle(fontSize: 11)),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _statPill(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
          Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
        ],
      ),
    );
  }
}
