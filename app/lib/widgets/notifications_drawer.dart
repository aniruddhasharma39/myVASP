import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/workforce_provider.dart';

class NotificationBellButton extends StatefulWidget {
  const NotificationBellButton({super.key});

  @override
  State<NotificationBellButton> createState() => _NotificationBellButtonState();
}

class _NotificationBellButtonState extends State<NotificationBellButton> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<WorkforceProvider>().fetchNotifications();
    });
  }

  void _openNotificationsSheet() {
    context.read<WorkforceProvider>().fetchNotifications();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _NotificationsSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unread = context.watch<WorkforceProvider>().unreadNotificationsCount;
    return IconButton(
      tooltip: 'Notifications',
      onPressed: _openNotificationsSheet,
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text('$unread'),
        child: const Icon(Icons.notifications_outlined),
      ),
    );
  }
}

class _NotificationsSheet extends StatelessWidget {
  const _NotificationsSheet();

  @override
  Widget build(BuildContext context) {
    final wp = context.watch<WorkforceProvider>();
    final items = wp.notifications;

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.7,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
            child: Row(
              children: [
                const Icon(Icons.notifications_active_outlined),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Notifications & Reminders',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: () => wp.fetchNotifications(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text('No notifications yet.'))
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (c, i) => const Divider(height: 1),
                    itemBuilder: (c, idx) {
                      final n = items[idx];
                      final isRead = n['is_read'] == true;
                      String timeStr = '';
                      try {
                        timeStr = DateFormat('dd MMM, hh:mm a')
                            .format(DateTime.parse(n['timestamp'].toString()).toLocal());
                      } catch (_) {}

                      return ListTile(
                        tileColor: isRead ? null : Colors.blue.withValues(alpha: 0.04),
                        leading: CircleAvatar(
                          backgroundColor: isRead ? Colors.grey.shade200 : Colors.blue.shade100,
                          child: Icon(
                            Icons.info_outline,
                            size: 18,
                            color: isRead ? Colors.grey.shade600 : Colors.blue.shade800,
                          ),
                        ),
                        title: Text(
                          (n['title'] ?? n['type'] ?? 'Update').toString(),
                          style: TextStyle(
                            fontWeight: isRead ? FontWeight.w500 : FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(n['message']?.toString() ?? ''),
                            if (timeStr.isNotEmpty)
                              Text(
                                timeStr,
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                              ),
                          ],
                        ),
                        onTap: () {
                          if (!isRead && n['id'] != null) {
                            wp.markRead(n['id'].toString());
                          }
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
