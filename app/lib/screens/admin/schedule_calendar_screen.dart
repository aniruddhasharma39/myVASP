import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';

class ScheduleCalendarScreen extends StatefulWidget {
  const ScheduleCalendarScreen({super.key});

  @override
  State<ScheduleCalendarScreen> createState() => _ScheduleCalendarScreenState();
}

class _ScheduleCalendarScreenState extends State<ScheduleCalendarScreen> {
  late DateTime _selectedMonth;
  final _workStartController = TextEditingController(text: '09:00');
  final _workEndController = TextEditingController(text: '18:00');
  final _arrivalStartController = TextEditingController(text: '08:30');
  final _arrivalEndController = TextEditingController(text: '10:30');
  final _departureStartController = TextEditingController(text: '17:30');
  final _departureEndController = TextEditingController(text: '20:00');
  final _halfDayCutoffController = TextEditingController(text: '13:00');
  final _workingHoursController = TextEditingController(text: '8.0');

  final Set<String> _holidays = {};
  final Set<String> _halfDays = {};
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _selectedMonth = DateTime.now();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData();
    });
  }

  @override
  void dispose() {
    _workStartController.dispose();
    _workEndController.dispose();
    _arrivalStartController.dispose();
    _arrivalEndController.dispose();
    _departureStartController.dispose();
    _departureEndController.dispose();
    _halfDayCutoffController.dispose();
    _workingHoursController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final provider = Provider.of<AdminProvider>(context, listen: false);
    await Future.wait([
      provider.fetchMonthConfig(_selectedMonth.year, _selectedMonth.month),
      provider.fetchMonthlySalary(_selectedMonth.year, _selectedMonth.month),
    ]);

    final config = provider.monthConfig;
    if (config != null) {
      setState(() {
        _workStartController.text = config['work_start_time'] ?? '09:00';
        _workEndController.text = config['work_end_time'] ?? '18:00';
        _arrivalStartController.text = config['arrival_window_start'] ?? '08:30';
        _arrivalEndController.text = config['arrival_window_end'] ?? '10:30';
        _departureStartController.text = config['departure_window_start'] ?? '17:30';
        _departureEndController.text = config['departure_window_end'] ?? '20:00';
        _halfDayCutoffController.text = config['half_day_cutoff'] ?? '13:00';
        _workingHoursController.text = (config['working_hours'] ?? 8.0).toString();

        _holidays.clear();
        if (config['holidays'] is List) {
          for (var h in config['holidays']) {
            _holidays.add(h.toString());
          }
        }

        _halfDays.clear();
        if (config['half_days'] is List) {
          for (var hd in config['half_days']) {
            _halfDays.add(hd.toString());
          }
        }
      });
    }
  }

  void _changeMonth(int offset) {
    setState(() {
      _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month + offset, 1);
    });
    _loadData();
  }

  void _toggleDayType(String dateStr) {
    setState(() {
      if (_holidays.contains(dateStr)) {
        _holidays.remove(dateStr);
        _halfDays.add(dateStr);
      } else if (_halfDays.contains(dateStr)) {
        _halfDays.remove(dateStr);
      } else {
        _holidays.add(dateStr);
      }
    });
  }

  bool _areAllSundaysHolidays(int daysInMonth) {
    var hasSunday = false;
    for (int day = 1; day <= daysInMonth; day++) {
      final date = DateTime(_selectedMonth.year, _selectedMonth.month, day);
      if (date.weekday == DateTime.sunday) {
        hasSunday = true;
        final dateStr = DateFormat('yyyy-MM-dd').format(date);
        if (!_holidays.contains(dateStr)) return false;
      }
    }
    return hasSunday;
  }

  void _toggleAllSundays(int daysInMonth) {
    final markAsWorking = _areAllSundaysHolidays(daysInMonth);
    setState(() {
      for (int day = 1; day <= daysInMonth; day++) {
        final date = DateTime(_selectedMonth.year, _selectedMonth.month, day);
        if (date.weekday == DateTime.sunday) {
          final dateStr = DateFormat('yyyy-MM-dd').format(date);
          _halfDays.remove(dateStr);
          if (markAsWorking) {
            _holidays.remove(dateStr);
          } else {
            _holidays.add(dateStr);
          }
        }
      }
    });
  }

  Future<void> _saveConfig() async {
    setState(() => _isSaving = true);
    final provider = Provider.of<AdminProvider>(context, listen: false);

    final payload = {
      'year': _selectedMonth.year,
      'month': _selectedMonth.month,
      'work_start_time': _workStartController.text.trim(),
      'work_end_time': _workEndController.text.trim(),
      'arrival_window_start': _arrivalStartController.text.trim(),
      'arrival_window_end': _arrivalEndController.text.trim(),
      'departure_window_start': _departureStartController.text.trim(),
      'departure_window_end': _departureEndController.text.trim(),
      'half_day_cutoff': _halfDayCutoffController.text.trim(),
      'working_hours': double.tryParse(_workingHoursController.text.trim()) ?? 8.0,
      'holidays': _holidays.toList(),
      'half_days': _halfDays.toList(),
      'working_days_pattern': 'ALL_DAYS',
    };

    final ok = await provider.saveMonthConfig(payload);
    await provider.fetchMonthlySalary(_selectedMonth.year, _selectedMonth.month);
    setState(() => _isSaving = false);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? 'Schedule and Month settings saved successfully!' : 'Failed to save settings.'),
          backgroundColor: ok ? Colors.green.shade700 : Colors.red.shade700,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AdminProvider>(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final salary = provider.salaryReport;

    final daysInMonth = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0).day;
    final monthTitle = DateFormat('MMMM yyyy').format(_selectedMonth);

    return Scaffold(
      body: provider.isMonthConfigLoading && _holidays.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Month Navigator & Actions
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.chevron_left),
                            onPressed: () => _changeMonth(-1),
                          ),
                          Text(
                            monthTitle,
                            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          IconButton(
                            icon: const Icon(Icons.chevron_right),
                            onPressed: () => _changeMonth(1),
                          ),
                        ],
                      ),
                      ElevatedButton.icon(
                        onPressed: _isSaving ? null : _saveConfig,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.save),
                        label: Text(_isSaving ? 'Saving...' : 'Save Schedule & Settings'),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          backgroundColor: colorScheme.primary,
                          foregroundColor: colorScheme.onPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Calendar Legend
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      _buildLegendItem(Colors.green.shade100, Colors.green.shade800, 'Working Day'),
                      _buildLegendItem(Colors.red.shade100, Colors.red.shade800, 'Non-Working / Holiday'),
                      _buildLegendItem(Colors.amber.shade100, Colors.amber.shade900, 'Half Day'),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Calendar Days Grid
                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Monthly Working Days & Holidays', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 4),
                                    Text('Click any date (including Sundays) to cycle: Working -> Non-Working (Holiday) -> Half Day', style: theme.textTheme.bodySmall),
                                  ],
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _toggleAllSundays(daysInMonth),
                                icon: Icon(_areAllSundaysHolidays(daysInMonth) ? Icons.work_outline : Icons.weekend_outlined, size: 18),
                                label: Text(_areAllSundaysHolidays(daysInMonth) ? 'Make All Sundays Working' : 'Mark All Sundays Non-Working'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 7,
                              crossAxisSpacing: 8,
                              mainAxisSpacing: 8,
                              childAspectRatio: 1.4,
                            ),
                            itemCount: daysInMonth,
                            itemBuilder: (context, index) {
                              final day = index + 1;
                              final date = DateTime(_selectedMonth.year, _selectedMonth.month, day);
                              final dateStr = DateFormat('yyyy-MM-dd').format(date);
                              final weekdayLabel = DateFormat('EEE').format(date);
                              final isHoliday = _holidays.contains(dateStr);
                              final isHalfDay = _halfDays.contains(dateStr);

                              Color bgColor = Colors.green.shade50;
                              Color borderColor = Colors.green.shade300;
                              Color textColor = Colors.green.shade900;
                              String statusText = 'Working';

                              if (isHoliday) {
                                bgColor = Colors.red.shade50;
                                borderColor = Colors.red.shade300;
                                textColor = Colors.red.shade900;
                                statusText = 'Non-Working';
                              } else if (isHalfDay) {
                                bgColor = Colors.amber.shade50;
                                borderColor = Colors.amber.shade300;
                                textColor = Colors.amber.shade900;
                                statusText = 'Half Day';
                              }

                              return InkWell(
                                onTap: () => _toggleDayType(dateStr),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: bgColor,
                                    border: Border.all(color: borderColor, width: 1.2),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '$day $weekdayLabel',
                                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textColor),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        statusText,
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textColor),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Working Schedule & Shift Constraint Rules
                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.access_time_filled, color: colorScheme.primary),
                              const SizedBox(width: 8),
                              Text('Shift Schedule & Punch Window Constraints', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text('Define regular shift timings, allowable arrival/departure grace windows, and half-day cutoff limits.', style: theme.textTheme.bodySmall),
                          const SizedBox(height: 20),
                          Wrap(
                            spacing: 16,
                            runSpacing: 16,
                            children: [
                              _buildTimeField('Work Start Time', _workStartController, 'e.g. 09:00'),
                              _buildTimeField('Work End Time', _workEndController, 'e.g. 18:00'),
                              _buildTimeField('Arrival Window Start', _arrivalStartController, 'e.g. 08:30'),
                              _buildTimeField('Arrival Window End (Late Cutoff)', _arrivalEndController, 'e.g. 10:30'),
                              _buildTimeField('Departure Window Start', _departureStartController, 'e.g. 17:30'),
                              _buildTimeField('Departure Window End', _departureEndController, 'e.g. 20:00'),
                              _buildTimeField('Half-Day Cutoff Time', _halfDayCutoffController, 'e.g. 13:00'),
                              _buildTimeField('Daily Working Hours', _workingHoursController, 'e.g. 8.0', isNumeric: true),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Monthly Salary Calculation & Attendance Overview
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
                              Row(
                                children: [
                                  Icon(Icons.payments_outlined, color: colorScheme.primary),
                                  const SizedBox(width: 8),
                                  Text('Monthly Salary & Attendance Report', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                                ],
                              ),
                              if (salary != null)
                                Chip(
                                  label: Text(
                                    'Total Working Days: ${salary['total_working_days'] ?? 0} | Hours: ${salary['total_working_hours'] ?? 0} hrs',
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  backgroundColor: colorScheme.secondaryContainer,
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text('Salary calculation formula: (Present Days + 0.5 × Half Days) / Total Working Days × 100', style: theme.textTheme.bodySmall),
                          const SizedBox(height: 16),
                          if (salary == null || salary['employees'] == null)
                            const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                          else
                            _buildSalaryTable(salary['employees'] as List<dynamic>, theme),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildLegendItem(Color bg, Color text, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: text.withOpacity(0.5)),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _buildTimeField(String label, TextEditingController controller, String hint, {bool isNumeric = false}) {
    return SizedBox(
      width: 260,
      child: TextField(
        controller: controller,
        keyboardType: isNumeric ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        ),
      ),
    );
  }

  Widget _buildSalaryTable(List<dynamic> employees, ThemeData theme) {
    if (employees.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24.0),
        child: Center(child: Text('No active employees enrolled.')),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: const [
          DataColumn(label: Text('Employee Name', style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text('Role', style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text('Fingerprint ID', style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text('Month Working Days', style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text('Present Days', style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text('Absent Days', style: TextStyle(fontWeight: FontWeight.bold))),
          DataColumn(label: Text('Attendance % (Salary)', style: TextStyle(fontWeight: FontWeight.bold))),
        ],
        rows: employees.map((emp) {
          final double pct = (emp['attendance_percentage'] is num) ? (emp['attendance_percentage'] as num).toDouble() : 0.0;
          Color pctColor = Colors.green.shade800;
          if (pct < 75.0) pctColor = Colors.red.shade800;
          else if (pct < 90.0) pctColor = Colors.amber.shade900;

          return DataRow(
            cells: [
              DataCell(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(emp['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(emp['email'] ?? '', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                  ],
                ),
              ),
              DataCell(Text(emp['role'] ?? '')),
              DataCell(Text(emp['fingerprint_id'] != null ? '#${emp['fingerprint_id']}' : 'Unmapped')),
              DataCell(Text('${emp['total_working_days'] ?? 0} days')),
              DataCell(Text('${emp['present_days'] ?? 0} days', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold))),
              DataCell(Text('${emp['absent_days'] ?? 0} days', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold))),
              DataCell(
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: pctColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: pctColor.withOpacity(0.4)),
                  ),
                  child: Text(
                    '${pct.toStringAsFixed(1)}%',
                    style: TextStyle(color: pctColor, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }
}
