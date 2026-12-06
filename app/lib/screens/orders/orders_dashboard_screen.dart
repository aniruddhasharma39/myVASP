import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/procurement_provider.dart';
import '../../theme/app_theme.dart';
import 'create_order_sheet.dart';
import 'order_detail_screen.dart';

class OrdersDashboardScreen extends StatefulWidget {
  const OrdersDashboardScreen({super.key});

  @override
  State<OrdersDashboardScreen> createState() => _OrdersDashboardScreenState();
}

class _OrdersDashboardScreenState extends State<OrdersDashboardScreen> {
  String _statusFilter = 'ALL';
  String _groupBy = 'ALL'; // ALL, MONTH, PROJECT, EMPLOYEE, SUPPLIER
  String _searchQuery = '';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final isAdmin = context.read<AuthProvider>().isAdmin;
    final proc = context.read<ProcurementProvider>();
    if (isAdmin) {
      await proc.fetchAdminOverview();
    } else {
      await proc.fetchOrders();
    }
  }

  String _fmtDate(dynamic iso) {
    if (iso == null) return '-';
    try {
      return DateFormat('dd MMM yyyy').format(DateTime.parse(iso.toString()).toLocal());
    } catch (_) {
      return '-';
    }
  }

  String _groupKey(Map<String, dynamic> o) {
    switch (_groupBy) {
      case 'MONTH':
        try {
          return DateFormat('MMMM yyyy').format(DateTime.parse(o['order_date'].toString()).toLocal());
        } catch (_) {
          return 'Unknown Month';
        }
      case 'PROJECT':
        final allocs = o['allocations'] as List<dynamic>? ?? [];
        if (allocs.isEmpty) return 'General Organisational Resource';
        return allocs.first['project']?['name']?.toString() ?? 'General Organisational Resource';
      case 'EMPLOYEE':
        return o['orderedBy']?['name']?.toString() ?? 'Employee';
      case 'SUPPLIER':
        return o['supplier_name']?.toString() ?? 'Supplier';
      default:
        return 'ALL';
    }
  }

  Widget _kpiPill(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
          Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final proc = context.watch<ProcurementProvider>();
    final isAdmin = context.watch<AuthProvider>().isAdmin;
    final summary = proc.overview?['summary'] as Map<String, dynamic>?;

    final filtered = proc.orders.where((o) {
      if (_statusFilter != 'ALL' && o['order_status'] != _statusFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final t = (o['title'] ?? '').toString().toLowerCase();
        final s = (o['supplier_name'] ?? '').toString().toLowerCase();
        final c = (o['order_code'] ?? '').toString().toLowerCase();
        if (!t.contains(q) && !s.contains(q) && !c.contains(q)) return false;
      }
      return true;
    }).toList();

    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final o in filtered) {
      final k = _groupKey(o);
      grouped.putIfAbsent(k, () => []).add(o);
    }

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final created = await CreateOrderSheet.show(context);
          if (created != null && mounted) _load();
        },
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('New Order'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (isAdmin && summary != null) ...[
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _kpiPill('Total Orders', '${summary['total_orders'] ?? 0}', AppTheme.brandAccent),
                  _kpiPill('Total Value', ProcurementProvider.formatInr(summary['total_value_paise']), Colors.indigo),
                  _kpiPill('In Transit', '${summary['in_transit'] ?? 0}', Colors.blue.shade700),
                  _kpiPill('Overdue', '${summary['overdue_deliveries'] ?? 0}', Colors.red.shade700),
                  _kpiPill('Delivered', '${summary['delivered_orders'] ?? 0}', Colors.green.shade700),
                  _kpiPill('Pending Invoices', '${summary['pending_invoices'] ?? 0}', Colors.amber.shade800),
                ],
              ),
              const SizedBox(height: 14),
            ],

            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Search order, supplier, code...',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  ),
                ),
                DropdownButton<String>(
                  value: _statusFilter,
                  items: const [
                    DropdownMenuItem(value: 'ALL', child: Text('All Statuses')),
                    DropdownMenuItem(value: 'ORDERED', child: Text('Ordered')),
                    DropdownMenuItem(value: 'SHIPPED', child: Text('Shipped')),
                    DropdownMenuItem(value: 'DELIVERED', child: Text('Delivered')),
                    DropdownMenuItem(value: 'CANCELLED', child: Text('Cancelled')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _statusFilter = v);
                  },
                ),
                DropdownButton<String>(
                  value: _groupBy,
                  items: const [
                    DropdownMenuItem(value: 'ALL', child: Text('Flat List')),
                    DropdownMenuItem(value: 'MONTH', child: Text('Month-Wise')),
                    DropdownMenuItem(value: 'PROJECT', child: Text('Project-Wise')),
                    DropdownMenuItem(value: 'EMPLOYEE', child: Text('Employee-Wise')),
                    DropdownMenuItem(value: 'SUPPLIER', child: Text('Supplier-Wise')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _groupBy = v);
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),

            if (proc.isLoading && proc.orders.isEmpty)
              const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
            else if (filtered.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(child: Text('No procurement orders recorded yet. Click "New Order" to add one.')),
                ),
              )
            else if (_groupBy == 'ALL')
              ...filtered.map(_buildOrderCard)
            else
              ...grouped.entries.map((entry) {
                final groupTotal = entry.value.fold<int>(
                  0,
                  (s, o) => s + ((o['total_paise'] ?? 0) as int),
                );
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ExpansionTile(
                    initiallyExpanded: true,
                    title: Text(entry.key, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${entry.value.length} orders • ${ProcurementProvider.formatInr(groupTotal)}'),
                    children: entry.value.map(_buildOrderCard).toList(),
                  ),
                );
              }),
            const SizedBox(height: 72),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> o) {
    final allocs = o['allocations'] as List<dynamic>? ?? [];
    final projectLabel = allocs.isEmpty
        ? 'General Resource'
        : (allocs.first['project']?['name']?.toString() ?? 'General Resource');

    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => OrderDetailScreen(
              orderId: o['id'].toString(),
              initialTitle: o['title'].toString(),
            ),
          ),
        ),
        leading: CircleAvatar(
          backgroundColor: AppTheme.brandAccent.withValues(alpha: 0.1),
          child: const Icon(Icons.inventory_2_outlined, color: AppTheme.brandAccent),
        ),
        title: Text(
          '${o['title']} (${o['order_code']})',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        subtitle: Text(
          '${o['supplier_name']} • $projectLabel • ETA: ${_fmtDate(o['current_eta'])} • By ${o['orderedBy']?['name'] ?? ''}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              ProcurementProvider.formatInr(o['total_paise']),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 4),
            AppTheme.statusBadge(o['delivery_health']?.toString() ?? 'ON_TRACK', compact: true),
          ],
        ),
      ),
    );
  }
}
