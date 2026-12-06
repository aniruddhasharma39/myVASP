import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/admin_provider.dart';
import 'approval_dashboard.dart';
import 'mapping_dashboard.dart';

/// Combined Users & Approvals section with tabs for the full employee directory
/// (fingerprint mapping) and pending registration approvals/rejections.
class UsersSectionScreen extends StatelessWidget {
  const UsersSectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pendingCount = context.watch<AdminProvider>().pendingUsers.length;
    final colorScheme = Theme.of(context).colorScheme;

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Material(
            color: colorScheme.surface,
            child: TabBar(
              labelColor: colorScheme.primary,
              unselectedLabelColor: colorScheme.onSurfaceVariant,
              indicatorColor: colorScheme.primary,
              tabs: [
                const Tab(
                  icon: Icon(Icons.people_alt_outlined, size: 20),
                  text: 'All Users',
                ),
                Tab(
                  icon: Badge(
                    isLabelVisible: pendingCount > 0,
                    label: Text('$pendingCount'),
                    child: const Icon(Icons.how_to_reg_outlined, size: 20),
                  ),
                  text: 'Approvals',
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          const Expanded(
            child: TabBarView(
              children: [
                MappingDashboard(),
                ApprovalDashboard(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
