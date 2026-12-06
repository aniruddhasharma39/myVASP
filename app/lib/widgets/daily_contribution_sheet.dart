import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/projects_provider.dart';
import '../providers/workforce_provider.dart';

/// Modal bottom sheet / dialog for submitting a daily work contribution
/// or an attendance exception request.
class DailyContributionSheet extends StatefulWidget {
  final String? initialProjectId;
  final String? initialSubProjectId;
  final String? initialModuleId;

  const DailyContributionSheet({
    super.key,
    this.initialProjectId,
    this.initialSubProjectId,
    this.initialModuleId,
  });

  static Future<bool?> show(
    BuildContext context, {
    String? projectId,
    String? subProjectId,
    String? moduleId,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => DailyContributionSheet(
        initialProjectId: projectId,
        initialSubProjectId: subProjectId,
        initialModuleId: moduleId,
      ),
    );
  }

  @override
  State<DailyContributionSheet> createState() => _DailyContributionSheetState();
}

class _DailyContributionSheetState extends State<DailyContributionSheet> {
  bool _isExceptionMode = false;
  bool _submitting = false;

  String? _projectId;
  String? _subProjectId;
  String? _moduleId;
  String _workCategory = 'PROJECT_MODULE';
  String _moduleStatus = 'IN_PROGRESS';
  double _updatedProgress = 0;
  double _previousProgress = 0;

  final _workCtrl = TextEditingController();
  final _hoursCtrl = TextEditingController(text: '2.0');
  final _blockerCtrl = TextEditingController();
  final _nextCtrl = TextEditingController();

  String _exceptionType = 'MEETING_TRAINING';
  final _exceptionReasonCtrl = TextEditingController();

  static const _workCategories = [
    'PROJECT_MODULE',
    'MEETING',
    'TRAINING',
    'ADMIN_WORK',
    'RESEARCH',
    'BLOCKED_SUPPORT',
  ];

  static const _exceptionTypes = [
    'NO_PROJECT_ASSIGNED',
    'MEETING_TRAINING',
    'ADMIN_ACTIVITY',
    'RESEARCH',
    'BLOCKED_ALL_DAY',
    'EMERGENCY',
    'SYSTEM_FAILURE',
  ];

  @override
  void initState() {
    super.initState();
    _projectId = widget.initialProjectId;
    _subProjectId = widget.initialSubProjectId;
    _moduleId = widget.initialModuleId;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pp = context.read<ProjectsProvider>();
      if (pp.projects.isEmpty) {
        pp.fetchProjects();
      } else {
        _syncModuleDefaults(pp.projects);
      }
    });
  }

  @override
  void dispose() {
    _workCtrl.dispose();
    _hoursCtrl.dispose();
    _blockerCtrl.dispose();
    _nextCtrl.dispose();
    _exceptionReasonCtrl.dispose();
    super.dispose();
  }

  void _syncModuleDefaults(List<Map<String, dynamic>> projects) {
    if (_moduleId == null) return;
    for (final p in projects) {
      for (final s in (p['subProjects'] as List<dynamic>? ?? [])) {
        for (final m in (s['modules'] as List<dynamic>? ?? [])) {
          if (m['id'] == _moduleId) {
            setState(() {
              _projectId = p['id']?.toString();
              _subProjectId = s['id']?.toString();
              _previousProgress = ((m['progress_percent'] ?? 0) as num).toDouble();
              _updatedProgress = _previousProgress;
              _moduleStatus = m['status']?.toString() ?? 'IN_PROGRESS';
            });
            return;
          }
        }
      }
    }
  }

  Future<void> _submitContribution({required bool isDraft}) async {
    if (_workCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please describe the work performed.')),
      );
      return;
    }

    setState(() => _submitting = true);
    final wp = context.read<WorkforceProvider>();
    final ok = await wp.submitContribution({
      'project_id': _projectId,
      'sub_project_id': _subProjectId,
      'module_id': _moduleId,
      'work_category': _workCategory,
      'work_performed': _workCtrl.text.trim(),
      'previous_progress': _previousProgress.round(),
      'updated_progress': _updatedProgress.round(),
      'time_spent_hours': double.tryParse(_hoursCtrl.text.trim()) ?? 0.0,
      'module_status': _moduleId != null ? _moduleStatus : null,
      'blockers_notes': _blockerCtrl.text.trim(),
      'next_planned_action': _nextCtrl.text.trim(),
      'is_draft': isDraft,
    });

    if (!mounted) return;
    setState(() => _submitting = false);

    if (ok) {
      if (_projectId != null) {
        context.read<ProjectsProvider>().fetchProjects();
      }
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isDraft ? 'Draft saved.' : 'Daily work contribution submitted!'),
          backgroundColor: Colors.green.shade700,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(wp.errorMessage ?? 'Failed to submit contribution.'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _submitException() async {
    if (_exceptionReasonCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a reason for the exception.')),
      );
      return;
    }

    setState(() => _submitting = true);
    final wp = context.read<WorkforceProvider>();
    final ok = await wp.submitException(_exceptionType, _exceptionReasonCtrl.text.trim());
    if (!mounted) return;
    setState(() => _submitting = false);

    if (ok) {
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Exception request sent for admin approval.'),
          backgroundColor: Colors.orange.shade800,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(wp.errorMessage ?? 'Failed to submit exception.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectsProvider>().projects;
    final selectedProject = _projectId == null
        ? null
        : projects.cast<Map<String, dynamic>?>().firstWhere(
              (p) => p?['id'] == _projectId,
              orElse: () => null,
            );
    final subProjects = (selectedProject?['subProjects'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final selectedSub = _subProjectId == null
        ? null
        : subProjects.cast<Map<String, dynamic>?>().firstWhere(
              (s) => s?['id'] == _subProjectId,
              orElse: () => null,
            );
    final modules = (selectedSub?['modules'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.assignment_turned_in_outlined),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Daily Work Contribution',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Log Contribution')),
                ButtonSegment(value: true, label: Text('Exception Request')),
              ],
              selected: {_isExceptionMode},
              onSelectionChanged: (s) => setState(() => _isExceptionMode = s.first),
            ),
            const SizedBox(height: 16),
            if (_isExceptionMode) ...[
              DropdownButtonFormField<String>(
                initialValue: _exceptionType,
                decoration: const InputDecoration(
                  labelText: 'Exception Scenario',
                  border: OutlineInputBorder(),
                ),
                items: _exceptionTypes
                    .map((t) => DropdownMenuItem(
                          value: t,
                          child: Text(t.replaceAll('_', ' ')),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _exceptionType = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _exceptionReasonCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reason / Details *',
                  hintText: 'Explain meeting, training, emergency, or absence of project assignment...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _submitting ? null : _submitException,
                  icon: const Icon(Icons.send),
                  label: Text(_submitting ? 'Submitting...' : 'Submit Exception for Approval'),
                ),
              ),
            ] else ...[
              DropdownButtonFormField<String>(
                initialValue: _workCategory,
                decoration: const InputDecoration(
                  labelText: 'Work Category',
                  border: OutlineInputBorder(),
                ),
                items: _workCategories
                    .map((c) => DropdownMenuItem(
                          value: c,
                          child: Text(c.replaceAll('_', ' ')),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _workCategory = v);
                },
              ),
              const SizedBox(height: 12),
              if (projects.isNotEmpty) ...[
                DropdownButtonFormField<String?>(
                  initialValue: _projectId,
                  decoration: const InputDecoration(
                    labelText: 'Parent Project',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('General / Non-Project')),
                    ...projects.map((p) => DropdownMenuItem<String?>(
                          value: p['id']?.toString(),
                          child: Text(p['name']?.toString() ?? ''),
                        )),
                  ],
                  onChanged: (v) => setState(() {
                    _projectId = v;
                    _subProjectId = null;
                    _moduleId = null;
                  }),
                ),
                const SizedBox(height: 12),
              ],
              if (subProjects.isNotEmpty) ...[
                DropdownButtonFormField<String?>(
                  initialValue: _subProjectId,
                  decoration: const InputDecoration(
                    labelText: 'Sub-Project',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('None')),
                    ...subProjects.map((s) => DropdownMenuItem<String?>(
                          value: s['id']?.toString(),
                          child: Text(s['name']?.toString() ?? ''),
                        )),
                  ],
                  onChanged: (v) => setState(() {
                    _subProjectId = v;
                    _moduleId = null;
                  }),
                ),
                const SizedBox(height: 12),
              ],
              if (modules.isNotEmpty) ...[
                DropdownButtonFormField<String?>(
                  initialValue: _moduleId,
                  decoration: const InputDecoration(
                    labelText: 'Module',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('None')),
                    ...modules.map((m) => DropdownMenuItem<String?>(
                          value: m['id']?.toString(),
                          child: Text('${m['name']} (${m['progress_percent'] ?? 0}%)'),
                        )),
                  ],
                  onChanged: (v) {
                    setState(() {
                      _moduleId = v;
                      final mod = modules.cast<Map<String, dynamic>?>().firstWhere(
                            (m) => m?['id'] == v,
                            orElse: () => null,
                          );
                      if (mod != null) {
                        _previousProgress = ((mod['progress_percent'] ?? 0) as num).toDouble();
                        _updatedProgress = _previousProgress;
                        _moduleStatus = mod['status']?.toString() ?? 'IN_PROGRESS';
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _workCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Work Performed *',
                  hintText: 'Describe tasks, testing, debugging, or deliverables completed today...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              if (_moduleId != null) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Previous: ${_previousProgress.round()}%'),
                    Text(
                      'Updated Progress: ${_updatedProgress.round()}%',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                Slider(
                  value: _updatedProgress,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  label: '${_updatedProgress.round()}%',
                  onChanged: (v) => setState(() => _updatedProgress = v),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _moduleStatus,
                  decoration: const InputDecoration(
                    labelText: 'Module Status',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'IN_PROGRESS', child: Text('In Progress')),
                    DropdownMenuItem(value: 'BLOCKED', child: Text('Blocked')),
                    DropdownMenuItem(value: 'ON_HOLD', child: Text('On Hold')),
                    DropdownMenuItem(value: 'UNDER_REVIEW', child: Text('Under Review')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _moduleStatus = v);
                  },
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _hoursCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Time Spent (hrs)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _nextCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Next Planned Action',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _blockerCtrl,
                decoration: const InputDecoration(
                  labelText: 'Blockers / Dependencies (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _submitting ? null : () => _submitContribution(isDraft: true),
                      child: const Text('Save Draft'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _submitting ? null : () => _submitContribution(isDraft: false),
                      icon: const Icon(Icons.check_circle_outline),
                      label: Text(_submitting ? 'Submitting...' : 'Submit Contribution'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
