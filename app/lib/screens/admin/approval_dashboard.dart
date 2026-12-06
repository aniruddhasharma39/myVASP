import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';

class ApprovalDashboard extends StatefulWidget {
  const ApprovalDashboard({super.key});

  @override
  State<ApprovalDashboard> createState() => _ApprovalDashboardState();
}

class _ApprovalDashboardState extends State<ApprovalDashboard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Provider.of<AdminProvider>(context, listen: false).fetchPendingUsers();
    });
  }

  Future<void> _handleAction(String userId, String status, String userName) async {
    final adminProvider = Provider.of<AdminProvider>(context, listen: false);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(status == 'ACCEPTED' ? 'Approve Registration?' : 'Reject Registration?'),
        content: Text('Are you sure you want to $status $userName?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: status == 'REJECTED' ? Colors.red : null,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(status == 'ACCEPTED' ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final success = await adminProvider.updateUserStatus(userId, status);
      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('User $userName has been $status.')),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(adminProvider.pendingError ?? 'Failed to update user status.'),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final adminProvider = Provider.of<AdminProvider>(context);
    final colorScheme = Theme.of(context).colorScheme;

    return RefreshIndicator(
      onRefresh: () => adminProvider.fetchPendingUsers(),
      child: adminProvider.isPendingLoading && adminProvider.pendingUsers.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : adminProvider.pendingError != null && adminProvider.pendingUsers.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.error_outline, size: 48, color: colorScheme.error),
                        const SizedBox(height: 12),
                        Text(adminProvider.pendingError!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => adminProvider.fetchPendingUsers(),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : adminProvider.pendingUsers.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.how_to_reg_outlined, size: 56, color: colorScheme.outline),
                          const SizedBox(height: 16),
                          Text(
                            'No pending registration requests',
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
                      itemCount: adminProvider.pendingUsers.length,
                      itemBuilder: (context, index) {
                        final user = adminProvider.pendingUsers[index];
                        final dateStr = user.createdAt != null
                            ? DateFormat('dd MMM yyyy, hh:mm a').format(user.createdAt!.toLocal())
                            : 'Recently';

                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      child: Text(user.name.isNotEmpty ? user.name[0].toUpperCase() : 'U'),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            user.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                          ),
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
                                    Chip(
                                      label: const Text('PENDING', style: TextStyle(fontSize: 10)),
                                      backgroundColor: Colors.amber.shade100,
                                      padding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Requested: $dateStr',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.outline,
                                  ),
                                ),
                                const Divider(height: 24),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    OutlinedButton(
                                      onPressed: () => _handleAction(user.id, 'REJECTED', user.name),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.red,
                                        side: const BorderSide(color: Colors.red),
                                      ),
                                      child: const Text('Reject'),
                                    ),
                                    const SizedBox(width: 12),
                                    FilledButton(
                                      onPressed: () => _handleAction(user.id, 'ACCEPTED', user.name),
                                      child: const Text('Accept'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}

