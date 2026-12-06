import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';
import '../../models/user_model.dart';

class MappingDashboard extends StatefulWidget {
  const MappingDashboard({super.key});

  @override
  State<MappingDashboard> createState() => _MappingDashboardState();
}

class _MappingDashboardState extends State<MappingDashboard> {
  String _filter = 'ALL'; // 'ALL', 'MAPPED', 'UNMAPPED'
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Provider.of<AdminProvider>(context, listen: false).fetchUsers();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showMappingDialog(BuildContext context, UserModel user, {bool isRemap = false}) {
    final adminProvider = Provider.of<AdminProvider>(context, listen: false);
    adminProvider.startMapping(user.id);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return Consumer<AdminProvider>(
          builder: (context, provider, child) {
            final status = provider.mappingStatus;
            final reason = provider.mappingReason;
            final fpId = provider.mappedFingerprintId;

            Widget content;
            List<Widget> actions = [];

            if (status == 'waiting') {
              content = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 16),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 24),
                  Text(
                    isRemap ? 'Remapping Fingerprint...' : 'Enrolling Fingerprint...',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Place ${user.name}\'s finger on the ESP32 scanner now.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Follow LCD prompts: Scan 1 -> Remove -> Scan 2',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              );
              actions = [
                TextButton(
                  onPressed: () {
                    provider.resetMappingState();
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Cancel'),
                ),
              ];
            } else if (status == 'success') {
              content = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 16),
                  const Icon(Icons.check_circle, color: Colors.green, size: 56),
                  const SizedBox(height: 16),
                  Text(
                    isRemap ? 'Remap Successful!' : 'Enrollment Successful!',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${user.name} is now mapped to Fingerprint ID #$fpId.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15),
                  ),
                ],
              );
              actions = [
                FilledButton(
                  onPressed: () {
                    provider.resetMappingState();
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Done'),
                ),
              ];
            } else {
              // 'failed' or 'timed out'
              final isTimeout = status == 'timed out';
              content = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 16),
                  Icon(
                    isTimeout ? Icons.timer_off_outlined : Icons.error_outline,
                    color: Colors.red,
                    size: 56,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isTimeout ? 'Enrollment Timed Out' : 'Enrollment Failed',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    reason ?? 'The hardware did not complete fingerprint scan.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14),
                  ),
                ],
              );
              actions = [
                TextButton(
                  onPressed: () {
                    provider.resetMappingState();
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  onPressed: () => provider.startMapping(user.id),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ];
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              content: content,
              actions: actions,
            );
          },
        );
      },
    );
  }

  void _confirmUnmap(BuildContext context, UserModel user) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unmap Fingerprint?'),
        content: Text(
          'Are you sure you want to remove the fingerprint mapping (Slot #${user.fingerprintId}) for ${user.name}?\n\nThey will need to be remapped before using biometric attendance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.of(ctx).pop();
              final provider = Provider.of<AdminProvider>(context, listen: false);
              await provider.unmapFingerprint(user.id);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Unmapped fingerprint for ${user.name}')),
                );
              }
            },
            child: const Text('Unmap'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final adminProvider = Provider.of<AdminProvider>(context);
    final colorScheme = Theme.of(context).colorScheme;

    // Filter users list
    List<UserModel> displayedUsers = adminProvider.allUsers.where((u) {
      // Filter by mapping status
      if (_filter == 'MAPPED' && u.fingerprintId == null) return false;
      if (_filter == 'UNMAPPED' && u.fingerprintId != null) return false;

      // Filter by search query
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchName = u.name.toLowerCase().contains(q);
        final matchEmail = u.email.toLowerCase().contains(q);
        final matchFp = u.fingerprintId != null && u.fingerprintId.toString() == q;
        if (!matchName && !matchEmail && !matchFp) return false;
      }
      return true;
    }).toList();

    final totalCount = adminProvider.allUsers.length;
    final mappedCount = adminProvider.allUsers.where((u) => u.fingerprintId != null).length;
    final unmappedCount = adminProvider.allUsers.where((u) => u.fingerprintId == null).length;

    return RefreshIndicator(
      onRefresh: () => adminProvider.fetchUsers(),
      child: Column(
        children: [
          // 1. Search Bar & Filter Header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            color: colorScheme.surface,
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search by employee name, email or slot #...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              setState(() {
                                _searchController.clear();
                                _searchQuery = '';
                              });
                            },
                          )
                        : null,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (val) {
                    setState(() {
                      _searchQuery = val.trim();
                    });
                  },
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        selected: _filter == 'ALL',
                        label: Text('All Users ($totalCount)'),
                        onSelected: (_) => setState(() => _filter = 'ALL'),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        selected: _filter == 'MAPPED',
                        label: Text('Mapped ($mappedCount)'),
                        avatar: const Icon(Icons.check_circle, size: 16, color: Colors.green),
                        onSelected: (_) => setState(() => _filter = 'MAPPED'),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        selected: _filter == 'UNMAPPED',
                        label: Text('Unmapped ($unmappedCount)'),
                        avatar: const Icon(Icons.warning_amber_rounded, size: 16, color: Colors.orange),
                        onSelected: (_) => setState(() => _filter = 'UNMAPPED'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // 2. User Cards List
          Expanded(
            child: adminProvider.isUsersLoading && adminProvider.allUsers.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : adminProvider.usersError != null && adminProvider.allUsers.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.error_outline, size: 48, color: colorScheme.error),
                              const SizedBox(height: 12),
                              Text(adminProvider.usersError!, textAlign: TextAlign.center),
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                onPressed: () => adminProvider.fetchUsers(),
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : displayedUsers.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.people_outline, size: 56, color: colorScheme.outline),
                                const SizedBox(height: 16),
                                Text(
                                  _searchQuery.isNotEmpty
                                      ? 'No users match "$_searchQuery"'
                                      : 'No users in this view',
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
                            itemCount: displayedUsers.length,
                            itemBuilder: (context, index) {
                              final user = displayedUsers[index];
                              final isMapped = user.fingerprintId != null;

                              return Card(
                                margin: const EdgeInsets.only(bottom: 12),
                                elevation: 1,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(
                                    color: isMapped
                                        ? Colors.green.withOpacity(0.3)
                                        : Colors.orange.withOpacity(0.3),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          CircleAvatar(
                                            backgroundColor: isMapped
                                                ? Colors.green.shade100
                                                : Colors.orange.shade100,
                                            foregroundColor: isMapped
                                                ? Colors.green.shade800
                                                : Colors.orange.shade800,
                                            child: Text(
                                              user.name.isNotEmpty
                                                  ? user.name[0].toUpperCase()
                                                  : 'U',
                                              style: const TextStyle(fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        user.name,
                                                        style: const TextStyle(
                                                          fontWeight: FontWeight.bold,
                                                          fontSize: 16,
                                                        ),
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(
                                                          horizontal: 6, vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: colorScheme.surfaceContainerHighest,
                                                        borderRadius: BorderRadius.circular(4),
                                                      ),
                                                      child: Text(
                                                        user.role,
                                                        style: const TextStyle(fontSize: 10),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  user.email,
                                                  style: TextStyle(
                                                    color: colorScheme.onSurfaceVariant,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          // Biometric Slot Badge
                                          Chip(
                                            avatar: Icon(
                                              isMapped ? Icons.fingerprint : Icons.warning_amber_rounded,
                                              size: 16,
                                              color: isMapped ? Colors.green.shade800 : Colors.orange.shade900,
                                            ),
                                            label: Text(
                                              isMapped ? 'Slot #${user.fingerprintId}' : 'UNMAPPED',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: isMapped ? Colors.green.shade900 : Colors.orange.shade900,
                                              ),
                                            ),
                                            backgroundColor: isMapped ? Colors.green.shade50 : Colors.orange.shade50,
                                            padding: EdgeInsets.zero,
                                            visualDensity: VisualDensity.compact,
                                          ),
                                        ],
                                      ),
                                      const Divider(height: 20),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        children: [
                                          if (isMapped) ...[
                                            OutlinedButton.icon(
                                              onPressed: () => _confirmUnmap(context, user),
                                              icon: const Icon(Icons.link_off, size: 16),
                                              label: const Text('Unmap'),
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: Colors.red.shade700,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            FilledButton.tonalIcon(
                                              onPressed: () => _showMappingDialog(context, user, isRemap: true),
                                              icon: const Icon(Icons.sync, size: 18),
                                              label: const Text('Remap Fingerprint'),
                                            ),
                                          ] else ...[
                                            FilledButton.icon(
                                              onPressed: () => _showMappingDialog(context, user, isRemap: false),
                                              icon: const Icon(Icons.fingerprint),
                                              label: const Text('Map Fingerprint'),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
