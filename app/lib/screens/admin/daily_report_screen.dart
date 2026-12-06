import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';

class DailyReportScreen extends StatefulWidget {
  const DailyReportScreen({super.key});

  @override
  State<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends State<DailyReportScreen> {
  DateTime _selectedDate = DateTime.now();
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData();
    });

    // Auto-refresh notifications and daily report every 10 seconds
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) {
        final provider = Provider.of<AdminProvider>(context, listen: false);
        provider.fetchNotifications();
        final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
        provider.fetchDailyReport(date: dateStr);
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _loadData() {
    final provider = Provider.of<AdminProvider>(context, listen: false);
    final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
    provider.fetchDailyReport(date: dateStr);
    provider.fetchNotifications();
  }

  void _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );

    if (picked != null) {
      setState(() => _selectedDate = picked);
      _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AdminProvider>(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final report = provider.dailyReport;
    final notifications = provider.notifications;
    final summary = report?['summary'];
    final employees = (report?['employees'] as List<dynamic>?) ?? [];

    return Scaffold(
      body: provider.isDailyReportLoading && report == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Live Push Notification / Activity Feed Card
                  Card(
                    elevation: 2,
                    color: colorScheme.surfaceContainerHighest,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.notifications_active, color: colorScheme.primary, size: 20),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Live Punch Notifications & Activity Stream',
                                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                              TextButton.icon(
                                onPressed: () {
                                  provider.fetchNotifications();
                                  _loadData();
                                },
                                icon: const Icon(Icons.refresh, size: 16),
                                label: const Text('Refresh', style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                          const Divider(height: 12),
                          if (notifications.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8.0),
                              child: Text(
                                'No recent live punch activity. New entry/exit punches will appear here in real time.',
                                style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontStyle: FontStyle.italic),
                              ),
                            )
                          else
                            SizedBox(
                              height: 60,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: notifications.length,
                                itemBuilder: (context, idx) {
                                  final n = notifications[idx];
                                  final isEntry = n['type'] == 'ENTERED';
                                  final chipColor = isEntry ? Colors.green.shade50 : Colors.blue.shade50;
                                  final textColor = isEntry ? Colors.green.shade900 : Colors.blue.shade900;
                                  final borderColor = isEntry ? Colors.green.shade300 : Colors.blue.shade300;

                                  return Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: chipColor,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: borderColor),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          isEntry ? Icons.login : Icons.logout,
                                          size: 16,
                                          color: textColor,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          n['message'] ?? '',
                                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: textColor),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Header with Date Selector
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Daily Attendance & Shift Report',
                            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Date: ${DateFormat('EEEE, dd MMMM yyyy').format(_selectedDate)}',
                            style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                          ),
                        ],
                      ),
                      OutlinedButton.icon(
                        onPressed: _pickDate,
                        icon: const Icon(Icons.event),
                        label: Text(DateFormat('dd MMM yyyy').format(_selectedDate)),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Summary Metric Cards
                  if (summary != null)
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        _buildMetricCard('Total Employees', '${summary['total_employees'] ?? 0}', Icons.people, Colors.blue),
                        _buildMetricCard('Present', '${summary['present_count'] ?? 0}', Icons.check_circle, Colors.green),
                        _buildMetricCard('Absent', '${summary['absent_count'] ?? 0}', Icons.cancel, Colors.red),
                        _buildMetricCard('Late Arrivals', '${summary['late_count'] ?? 0}', Icons.watch_later, Colors.orange),
                        _buildMetricCard('Half Day', '${summary['half_day_count'] ?? 0}', Icons.timelapse, Colors.purple),
                      ],
                    ),
                  const SizedBox(height: 24),

                  // Detailed List of Employees: Who Came & Who Did Not
                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Employee Attendance Details',
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              if (summary != null && summary['is_holiday'] == true)
                                Chip(
                                  label: const Text('Non-Working / Holiday'),
                                  backgroundColor: Colors.grey.shade200,
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          if (employees.isEmpty)
                            const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24.0),
                                child: Text('No employees found.'),
                              ),
                            )
                          else
                            ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: employees.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (context, idx) {
                                final emp = employees[idx];
                                return _buildEmployeeTile(emp, theme);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildMetricCard(String title, String value, IconData icon, MaterialColor color) {
    return Container(
      width: 170,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color.shade900)),
              Icon(icon, size: 20, color: color.shade700),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color.shade900),
          ),
        ],
      ),
    );
  }

  Widget _buildEmployeeTile(dynamic emp, ThemeData theme) {
    final status = emp['status'] ?? 'ABSENT';
    Color badgeBg;
    Color badgeText;
    IconData badgeIcon;

    switch (status) {
      case 'PRESENT':
        badgeBg = Colors.green.shade100;
        badgeText = Colors.green.shade900;
        badgeIcon = Icons.check_circle_outline;
        break;
      case 'LATE':
        badgeBg = Colors.orange.shade100;
        badgeText = Colors.orange.shade900;
        badgeIcon = Icons.warning_amber_rounded;
        break;
      case 'HALF_DAY':
        badgeBg = Colors.purple.shade100;
        badgeText = Colors.purple.shade900;
        badgeIcon = Icons.timelapse;
        break;
      case 'HOLIDAY':
      case 'WEEK_OFF':
        badgeBg = Colors.grey.shade200;
        badgeText = Colors.grey.shade800;
        badgeIcon = Icons.beach_access;
        break;
      case 'ABSENT':
      default:
        badgeBg = Colors.red.shade100;
        badgeText = Colors.red.shade900;
        badgeIcon = Icons.cancel_outlined;
        break;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12.0),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: badgeBg,
            child: Text(
              (emp['name'] != null && emp['name'].toString().isNotEmpty) ? emp['name'][0].toUpperCase() : '?',
              style: TextStyle(fontWeight: FontWeight.bold, color: badgeText),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(emp['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 2),
                Text(
                  '${emp['email'] ?? ''} ${emp['fingerprint_id'] != null ? "• Scanner ID #${emp['fingerprint_id']}" : "• (No Scanner ID)"}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'First In: ${emp['first_punch'] ?? '--'}',
                  style: TextStyle(fontSize: 12, fontWeight: emp['first_punch'] != null ? FontWeight.bold : FontWeight.normal),
                ),
                Text(
                  'Last Out: ${emp['last_punch'] ?? '--'}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Worked: ${emp['hours_worked'] ?? '0.0 hrs'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                Text('Punches: ${emp['punch_count'] ?? 0}', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: badgeText.withOpacity(0.3)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(badgeIcon, size: 14, color: badgeText),
                const SizedBox(width: 4),
                Text(
                  status.replaceAll('_', ' '),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: badgeText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
