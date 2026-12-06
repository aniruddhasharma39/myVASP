import 'package:flutter/material.dart';
import 'daily_report_screen.dart';
import 'master_attendance_screen.dart';
import 'schedule_calendar_screen.dart';

/// Combined Attendance module section with tabs for Daily Report,
/// Schedule & Salary, and Raw Logs.
class AttendanceSectionScreen extends StatelessWidget {
  const AttendanceSectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          Material(
            color: colorScheme.surface,
            child: TabBar(
              labelColor: colorScheme.primary,
              unselectedLabelColor: colorScheme.onSurfaceVariant,
              indicatorColor: colorScheme.primary,
              tabs: const [
                Tab(
                  icon: Icon(Icons.assessment_outlined, size: 20),
                  text: 'Daily Report',
                ),
                Tab(
                  icon: Icon(Icons.calendar_month_outlined, size: 20),
                  text: 'Schedule & Salary',
                ),
                Tab(
                  icon: Icon(Icons.fact_check_outlined, size: 20),
                  text: 'Raw Logs',
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          const Expanded(
            child: TabBarView(
              children: [
                DailyReportScreen(),
                ScheduleCalendarScreen(),
                MasterAttendanceScreen(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
