import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';

class MasterAttendanceScreen extends StatefulWidget {
  const MasterAttendanceScreen({super.key});

  @override
  State<MasterAttendanceScreen> createState() => _MasterAttendanceScreenState();
}

class _MasterAttendanceScreenState extends State<MasterAttendanceScreen> {
  DateTime? _selectedDate;
  final _employeeFilterController = TextEditingController();
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _applyFilters();
    });

    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) {
        _applyFilters();
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _employeeFilterController.dispose();
    super.dispose();
  }

  void _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? now,
      firstDate: DateTime(2024),
      lastDate: now,
    );

    if (picked != null) {
      setState(() {
        _selectedDate = picked;
      });
      _applyFilters();
    }
  }

  void _applyFilters() {
    final dateStr = _selectedDate != null ? DateFormat('yyyy-MM-dd').format(_selectedDate!) : null;
    final userFilter = _employeeFilterController.text.trim();

    Provider.of<AdminProvider>(context, listen: false).fetchMasterAttendance(
      date: dateStr,
      userId: userFilter.isNotEmpty ? userFilter : null,
    );
  }

  void _clearFilters() {
    setState(() {
      _selectedDate = null;
      _employeeFilterController.clear();
    });
    Provider.of<AdminProvider>(context, listen: false).clearFilters();
  }

  @override
  Widget build(BuildContext context) {
    final adminProvider = Provider.of<AdminProvider>(context);
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        // Filter Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest,
            border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today, size: 16),
                      label: Text(
                        _selectedDate == null
                            ? 'Filter by Date'
                            : DateFormat('dd MMM yyyy').format(_selectedDate!),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                  if (_selectedDate != null || _employeeFilterController.text.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.filter_alt_off),
                      tooltip: 'Clear filters',
                      onPressed: _clearFilters,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _employeeFilterController,
                decoration: InputDecoration(
                  hintText: 'Filter by Employee UUID',
                  prefixIcon: const Icon(Icons.person_search, size: 20),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.search, size: 20),
                    onPressed: _applyFilters,
                  ),
                  isDense: true,
                  border: const OutlineInputBorder(),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                onSubmitted: (_) => _applyFilters(),
              ),
            ],
          ),
        ),

        // Attendance List
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => _applyFilters(),
            child: adminProvider.isMasterLoading && adminProvider.masterRecords.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : adminProvider.masterError != null && adminProvider.masterRecords.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.error_outline, size: 48, color: colorScheme.error),
                              const SizedBox(height: 12),
                              Text(adminProvider.masterError!, textAlign: TextAlign.center),
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                onPressed: _applyFilters,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : adminProvider.masterRecords.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.event_busy, size: 56, color: colorScheme.outline),
                                const SizedBox(height: 16),
                                Text(
                                  'No attendance records found',
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(16.0),
                            itemCount: adminProvider.masterRecords.length,
                            itemBuilder: (context, index) {
                              final record = adminProvider.masterRecords[index];
                              final dateFormatted = DateFormat('EEE, dd MMM yyyy').format(record.punchTime);
                              final timeFormatted = DateFormat('hh:mm:ss a').format(record.punchTime);
                              final isOffline = record.syncStatus == 'OFFLINE_SYNCED';

                              return Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: Padding(
                                  padding: const EdgeInsets.all(12.0),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: isOffline
                                            ? Colors.orange.shade100
                                            : colorScheme.primaryContainer,
                                        child: Icon(
                                          isOffline ? Icons.cloud_queue : Icons.fingerprint,
                                          color: isOffline
                                              ? Colors.orange.shade900
                                              : colorScheme.primary,
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              record.userName ?? 'Unknown Employee',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15,
                                              ),
                                            ),
                                            Text(
                                              record.userEmail ?? record.userId,
                                              style: TextStyle(
                                                color: colorScheme.onSurfaceVariant,
                                                fontSize: 12,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              '$dateFormatted • $timeFormatted',
                                              style: TextStyle(
                                                color: colorScheme.primary,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Chip(
                                            label: Text(
                                              record.syncStatus,
                                              style: TextStyle(
                                                fontSize: 9,
                                                color: isOffline ? Colors.orange.shade900 : colorScheme.primary,
                                              ),
                                            ),
                                            padding: EdgeInsets.zero,
                                            visualDensity: VisualDensity.compact,
                                          ),
                                          if (record.fingerprintId != null)
                                            Text(
                                              'FP #${record.fingerprintId}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: colorScheme.outline,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ),
      ],
    );
  }
}

