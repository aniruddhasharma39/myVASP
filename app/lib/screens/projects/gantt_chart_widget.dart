import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';

enum GanttZoom { daily, weekly, monthly, quarterly }

class GanttChartWidget extends StatefulWidget {
  final Map<String, dynamic> project;
  final void Function(Map<String, dynamic> module, Map<String, dynamic> subProject) onModuleTap;
  final bool isFullScreen;

  const GanttChartWidget({
    super.key,
    required this.project,
    required this.onModuleTap,
    this.isFullScreen = false,
  });

  @override
  State<GanttChartWidget> createState() => _GanttChartWidgetState();
}

class _GanttChartWidgetState extends State<GanttChartWidget> {
  GanttZoom _zoom = GanttZoom.daily;
  final Set<String> _collapsedSubs = {};
  final ScrollController _timelineScrollCtrl = ScrollController();

  double get _pxPerDay {
    switch (_zoom) {
      case GanttZoom.daily:
        return 34.0;
      case GanttZoom.weekly:
        return 14.0;
      case GanttZoom.monthly:
        return 6.0;
      case GanttZoom.quarterly:
        return 3.0;
    }
  }

  @override
  void dispose() {
    _timelineScrollCtrl.dispose();
    super.dispose();
  }

  DateTime _parseDate(dynamic val, DateTime fallback) {
    if (val == null) return fallback;
    return DateTime.tryParse(val.toString())?.toLocal() ?? fallback;
  }

  void _jumpToToday(DateTime minDate) {
    final now = DateTime.now();
    final days = now.difference(minDate).inDays;
    final offset = (days * _pxPerDay - 120).clamp(0.0, double.infinity);
    if (_timelineScrollCtrl.hasClients) {
      _timelineScrollCtrl.animateTo(
        offset,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
    }
  }

  void _openFullScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text('${widget.project['name']} — Gantt Chart'),
          ),
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: GanttChartWidget(
              project: widget.project,
              onModuleTap: widget.onModuleTap,
              isFullScreen: true,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final subProjects = (widget.project['subProjects'] as List<dynamic>? ?? [])
        .map((s) => Map<String, dynamic>.from(s as Map))
        .where((s) => s['is_archived'] != true)
        .toList();

    final now = DateTime.now();
    final projectCreated = _parseDate(widget.project['created_at'], now.subtract(const Duration(days: 7)));
    final projectDeadline = _parseDate(widget.project['current_deadline'], now.add(const Duration(days: 30)));

    DateTime minDate = DateTime(projectCreated.year, projectCreated.month, projectCreated.day)
        .subtract(const Duration(days: 3));
    DateTime maxDate = DateTime(projectDeadline.year, projectDeadline.month, projectDeadline.day)
        .add(const Duration(days: 14));

    for (final s in subProjects) {
      for (final m in (s['modules'] as List<dynamic>? ?? [])) {
        final ms = _parseDate(m['planned_start_date'], minDate);
        final me = _parseDate(m['planned_end_date'], maxDate);
        final bs = _parseDate(m['baseline_start_date'], ms);
        final be = _parseDate(m['baseline_end_date'], me);
        if (ms.isBefore(minDate)) minDate = ms.subtract(const Duration(days: 2));
        if (bs.isBefore(minDate)) minDate = bs.subtract(const Duration(days: 2));
        if (me.isAfter(maxDate)) maxDate = me.add(const Duration(days: 7));
        if (be.isAfter(maxDate)) maxDate = be.add(const Duration(days: 7));
      }
    }

    final totalDays = maxDate.difference(minDate).inDays.clamp(14, 730);
    final timelineWidth = totalDays * _pxPerDay;
    final todayOffset = now.difference(minDate).inDays * _pxPerDay;
    final deadlineOffset = projectDeadline.difference(minDate).inDays * _pxPerDay;

    // Build flat visible rows: Parent -> SubProject -> Modules
    final rows = <Map<String, dynamic>>[];
    rows.add({'type': 'PROJECT', 'data': widget.project});
    for (final sub in subProjects) {
      rows.add({'type': 'SUB', 'data': sub});
      if (!_collapsedSubs.contains(sub['id'])) {
        for (final m in (sub['modules'] as List<dynamic>? ?? [])) {
          rows.add({
            'type': 'MODULE',
            'data': Map<String, dynamic>.from(m as Map),
            'sub': sub,
          });
        }
      }
    }

    final isCompact = MediaQuery.of(context).size.width < 700;
    final leftPaneWidth = isCompact ? 185.0 : 320.0;
    const rowHeight = 46.0;
    const headerHeight = 46.0;

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Controls Bar
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Interactive Project Gantt Chart',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                SegmentedButton<GanttZoom>(
                  segments: const [
                    ButtonSegment(value: GanttZoom.daily, label: Text('Day')),
                    ButtonSegment(value: GanttZoom.weekly, label: Text('Week')),
                    ButtonSegment(value: GanttZoom.monthly, label: Text('Month')),
                    ButtonSegment(value: GanttZoom.quarterly, label: Text('Qtr')),
                  ],
                  selected: {_zoom},
                  onSelectionChanged: (s) => setState(() => _zoom = s.first),
                ),
                OutlinedButton.icon(
                  onPressed: () => _jumpToToday(minDate),
                  icon: const Icon(Icons.today, size: 16),
                  label: const Text('Today'),
                ),
                if (!widget.isFullScreen)
                  IconButton(
                    tooltip: 'Full Screen',
                    icon: const Icon(Icons.fullscreen),
                    onPressed: _openFullScreen,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            // Legend
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _legendDot(Colors.grey.shade400, 'Baseline'),
                _legendDot(AppTheme.brandAccent, 'Planned / Active'),
                _legendDot(Colors.green.shade700, 'Completed'),
                _legendDot(Colors.red.shade600, 'Blocked / Overdue'),
                _legendLine(Colors.blue, 'Today'),
                _legendLine(Colors.red.shade700, 'Project Deadline'),
              ],
            ),
            const SizedBox(height: 12),

            // Split Gantt Body (Sticky left table + Horizontal scrollable timeline)
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Sticky Left Hierarchy Table
                  SizedBox(
                    width: leftPaneWidth,
                    child: Column(
                      children: [
                        Container(
                          height: headerHeight,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            border: Border(
                              bottom: BorderSide(color: colorScheme.outlineVariant),
                              right: BorderSide(color: colorScheme.outlineVariant),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Hierarchy / Module',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                              ),
                              if (!isCompact)
                                const SizedBox(
                                  width: 68,
                                  child: Text(
                                    'Progress',
                                    textAlign: TextAlign.right,
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        ...rows.map((r) {
                          final type = r['type'];
                          final data = r['data'] as Map<String, dynamic>;
                          if (type == 'PROJECT') {
                            final stats = data['stats'] as Map<String, dynamic>? ?? {};
                            return Container(
                              height: rowHeight,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: AppTheme.brandNavy.withValues(alpha: 0.06),
                                border: Border(
                                  bottom: BorderSide(color: colorScheme.outlineVariant),
                                  right: BorderSide(color: colorScheme.outlineVariant),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.folder, size: 16, color: AppTheme.brandNavy),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      data['name']?.toString() ?? '',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                    ),
                                  ),
                                  if (!isCompact)
                                    Text(
                                      '${stats['progress_percent'] ?? 0}%',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                    ),
                                ],
                              ),
                            );
                          }
                          if (type == 'SUB') {
                            final subId = data['id'].toString();
                            final collapsed = _collapsedSubs.contains(subId);
                            final stats = data['stats'] as Map<String, dynamic>? ?? {};
                            return InkWell(
                              onTap: () => setState(() {
                                if (collapsed) {
                                  _collapsedSubs.remove(subId);
                                } else {
                                  _collapsedSubs.add(subId);
                                }
                              }),
                              child: Container(
                                height: rowHeight,
                                padding: const EdgeInsets.only(left: 16, right: 10),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerLow,
                                  border: Border(
                                    bottom: BorderSide(color: colorScheme.outlineVariant),
                                    right: BorderSide(color: colorScheme.outlineVariant),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      collapsed ? Icons.chevron_right : Icons.expand_more,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        data['name']?.toString() ?? '',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                                      ),
                                    ),
                                    if (!isCompact)
                                      Text(
                                        '${stats['progress_percent'] ?? 0}%',
                                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }

                          // MODULE row
                          final sub = r['sub'] as Map<String, dynamic>;
                          final assignee = data['assignedTo'] as Map<String, dynamic>?;
                          return InkWell(
                            onTap: () => widget.onModuleTap(data, sub),
                            child: Container(
                              height: rowHeight,
                              padding: const EdgeInsets.only(left: 30, right: 10),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                                  right: BorderSide(color: colorScheme.outlineVariant),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    data['is_milestone'] == true ? Icons.diamond : Icons.circle,
                                    size: data['is_milestone'] == true ? 13 : 8,
                                    color: AppTheme.statusColor(data['status']?.toString() ?? ''),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          data['name']?.toString() ?? '',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                                        ),
                                        if (assignee != null)
                                          Text(
                                            assignee['name']?.toString() ?? '',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (!isCompact)
                                    Text(
                                      '${data['progress_percent'] ?? 0}%',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),

                  // Scrollable Right Timeline
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _timelineScrollCtrl,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: timelineWidth,
                        child: Stack(
                          children: [
                            Column(
                              children: [
                                // Timeline Date Header
                                Container(
                                  height: headerHeight,
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceContainerHighest,
                                    border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
                                  ),
                                  child: Row(
                                    children: List.generate(totalDays, (dIdx) {
                                      final d = minDate.add(Duration(days: dIdx));
                                      final showLabel = _zoom == GanttZoom.daily ||
                                          (_zoom == GanttZoom.weekly && d.weekday == DateTime.monday) ||
                                          (_zoom == GanttZoom.monthly && d.day == 1) ||
                                          (_zoom == GanttZoom.quarterly && d.day == 1 && d.month % 3 == 1);
                                      return Container(
                                        width: _pxPerDay,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          border: Border(
                                            right: BorderSide(
                                              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                                            ),
                                          ),
                                        ),
                                        child: showLabel
                                            ? Text(
                                                _zoom == GanttZoom.daily
                                                    ? DateFormat('d/M').format(d)
                                                    : DateFormat('dd MMM').format(d),
                                                overflow: TextOverflow.visible,
                                                softWrap: false,
                                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
                                              )
                                            : null,
                                      );
                                    }),
                                  ),
                                ),

                                // Timeline Bars
                                ...rows.map((r) {
                                  final type = r['type'];
                                  final data = r['data'] as Map<String, dynamic>;
                                  if (type == 'PROJECT' || type == 'SUB') {
                                    final start = _parseDate(data['created_at'], minDate);
                                    final end = _parseDate(data['current_deadline'], projectDeadline);
                                    final left = (start.difference(minDate).inDays * _pxPerDay).clamp(0.0, timelineWidth);
                                    final width = ((end.difference(start).inDays + 1) * _pxPerDay).clamp(8.0, timelineWidth - left);
                                    return Container(
                                      height: rowHeight,
                                      decoration: BoxDecoration(
                                        border: Border(
                                          bottom: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                                        ),
                                      ),
                                      child: Stack(
                                        children: [
                                          Positioned(
                                            left: left,
                                            top: 17,
                                            child: Container(
                                              width: width,
                                              height: 10,
                                              decoration: BoxDecoration(
                                                color: type == 'PROJECT'
                                                    ? AppTheme.brandNavy.withValues(alpha: 0.35)
                                                    : Colors.blueGrey.withValues(alpha: 0.3),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }

                                  // MODULE BAR with Baseline + Planned + Progress + Indicators
                                  final sub = r['sub'] as Map<String, dynamic>;
                                  final start = _parseDate(data['planned_start_date'], minDate);
                                  final end = _parseDate(data['planned_end_date'], start.add(const Duration(days: 3)));
                                  final baseStart = _parseDate(data['baseline_start_date'], start);
                                  final baseEnd = _parseDate(data['baseline_end_date'], end);

                                  final baseLeft = (baseStart.difference(minDate).inDays * _pxPerDay).clamp(0.0, timelineWidth);
                                  final baseWidth = ((baseEnd.difference(baseStart).inDays + 1) * _pxPerDay).clamp(6.0, timelineWidth - baseLeft);

                                  final left = (start.difference(minDate).inDays * _pxPerDay).clamp(0.0, timelineWidth);
                                  final width = ((end.difference(start).inDays + 1) * _pxPerDay).clamp(14.0, timelineWidth - left);
                                  final pct = ((data['progress_percent'] ?? 0) as num).toDouble().clamp(0, 100) / 100.0;
                                  final status = data['status']?.toString() ?? 'PLANNED';
                                  final isOverdue = data['is_overdue'] == true;
                                  final barColor = isOverdue ? Colors.red.shade600 : AppTheme.statusColor(status);

                                  final hasDeps = (data['dependenciesAsDependent'] as List<dynamic>? ?? []).isNotEmpty;
                                  final hasMilestones = (data['milestones'] as List<dynamic>? ?? []).isNotEmpty;
                                  final hasNotes = (data['notes'] as List<dynamic>? ?? []).isNotEmpty;
                                  final isShifted = data['schedule_shifted'] == true;

                                  return Container(
                                    height: rowHeight,
                                    decoration: BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                                      ),
                                    ),
                                    child: Stack(
                                      children: [
                                        // Baseline Bar
                                        Positioned(
                                          left: baseLeft,
                                          top: 32,
                                          child: Tooltip(
                                            message: 'Baseline: ${DateFormat('dd MMM').format(baseStart)} – ${DateFormat('dd MMM').format(baseEnd)}',
                                            child: Container(
                                              width: baseWidth,
                                              height: 4,
                                              decoration: BoxDecoration(
                                                color: Colors.grey.shade400,
                                                borderRadius: BorderRadius.circular(2),
                                              ),
                                            ),
                                          ),
                                        ),
                                        // Planned / Execution Bar
                                        Positioned(
                                          left: left,
                                          top: 8,
                                          child: InkWell(
                                            onTap: () => widget.onModuleTap(data, sub),
                                            child: Tooltip(
                                              message: '${data['name']} (${(pct * 100).round()}%) • ${DateFormat('dd MMM').format(start)} – ${DateFormat('dd MMM').format(end)}',
                                              child: Container(
                                                width: width,
                                                height: 21,
                                                decoration: BoxDecoration(
                                                  color: barColor.withValues(alpha: 0.22),
                                                  border: Border.all(color: barColor, width: 1.2),
                                                  borderRadius: BorderRadius.circular(5),
                                                ),
                                                child: Stack(
                                                  children: [
                                                    FractionallySizedBox(
                                                      widthFactor: pct,
                                                      child: Container(
                                                        decoration: BoxDecoration(
                                                          color: barColor,
                                                          borderRadius: BorderRadius.circular(4),
                                                        ),
                                                      ),
                                                    ),
                                                    Center(
                                                      child: Padding(
                                                        padding: const EdgeInsets.symmetric(horizontal: 4),
                                                        child: Text(
                                                          '${(pct * 100).round()}%',
                                                          overflow: TextOverflow.clip,
                                                          style: TextStyle(
                                                            fontSize: 10,
                                                            fontWeight: FontWeight.bold,
                                                            color: pct > 0.5 ? Colors.white : barColor,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        // Contextual Icons right of bar
                                        Positioned(
                                          left: left + width + 6,
                                          top: 10,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (hasMilestones)
                                                const Tooltip(
                                                  message: 'Has Milestone',
                                                  child: Icon(Icons.diamond, size: 13, color: Colors.amber),
                                                ),
                                              if (hasDeps)
                                                const Tooltip(
                                                  message: 'Has Dependencies',
                                                  child: Icon(Icons.link, size: 14, color: Colors.indigo),
                                                ),
                                              if (status == 'BLOCKED')
                                                const Tooltip(
                                                  message: 'Blocked',
                                                  child: Icon(Icons.warning_amber_rounded, size: 14, color: Colors.red),
                                                ),
                                              if (isOverdue)
                                                const Tooltip(
                                                  message: 'Overdue',
                                                  child: Icon(Icons.schedule, size: 13, color: Colors.red),
                                                ),
                                              if (hasNotes)
                                                const Tooltip(
                                                  message: 'Has Timeline Notes',
                                                  child: Icon(Icons.chat_bubble_outline, size: 13, color: Colors.blueGrey),
                                                ),
                                              if (isShifted)
                                                const Tooltip(
                                                  message: 'Schedule Revised',
                                                  child: Icon(Icons.history, size: 13, color: Colors.deepPurple),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ),

                            // Vertical Today Line
                            if (todayOffset >= 0 && todayOffset <= timelineWidth)
                              Positioned(
                                left: todayOffset,
                                top: 0,
                                bottom: 0,
                                child: Container(width: 2, color: Colors.blue),
                              ),

                            // Vertical Parent Deadline Boundary
                            if (deadlineOffset >= 0 && deadlineOffset <= timelineWidth)
                              Positioned(
                                left: deadlineOffset,
                                top: 0,
                                bottom: 0,
                                child: Container(width: 2, color: Colors.red.shade700),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendDot(Color c, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }

  Widget _legendLine(Color c, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 2, height: 12, color: c),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}
