import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/procurement_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/vasp_app_bar.dart';
import '../reimbursements/create_claim_sheet.dart';

class OrderDetailScreen extends StatefulWidget {
  final String orderId;
  final String initialTitle;

  const OrderDetailScreen({
    super.key,
    required this.orderId,
    required this.initialTitle,
  });

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  static const _orderStages = ['ORDERED', 'CONFIRMED', 'SHIPPED', 'DELIVERED'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ProcurementProvider>().fetchOrderDetail(widget.orderId);
    });
  }

  String _fmtDate(dynamic iso) {
    if (iso == null) return 'Not set';
    try {
      return DateFormat('dd MMM yyyy').format(DateTime.parse(iso.toString()).toLocal());
    } catch (_) {
      return 'Not set';
    }
  }

  Future<void> _showReviseEtaDialog(Map<String, dynamic> order) async {
    DateTime eta =
        DateTime.tryParse((order['current_eta'] ?? '').toString()) ?? DateTime.now().add(const Duration(days: 3));
    final reasonCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Revise Expected Delivery'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final p = await showDatePicker(
                    context: ctx,
                    initialDate: eta,
                    firstDate: DateTime(2024),
                    lastDate: DateTime(2035),
                  );
                  if (p != null) setD(() => eta = p);
                },
                icon: const Icon(Icons.event),
                label: Text('New ETA: ${DateFormat('dd MMM yyyy').format(eta)}'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Mandatory Reason *',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (reasonCtrl.text.trim().isEmpty) return;
                await context
                    .read<ProcurementProvider>()
                    .reviseEta(widget.orderId, eta.toIso8601String(), reasonCtrl.text.trim());
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save Revision'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showGoodsReceiptDialog() async {
    final recvCtrl = TextEditingController(text: '1');
    final accCtrl = TextEditingController(text: '1');
    final dmgCtrl = TextEditingController(text: '0');
    final missCtrl = TextEditingController(text: '0');
    final remarksCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Physical Goods Receipt'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: recvCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Received Qty', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: accCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Accepted Qty', border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: dmgCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Damaged Qty', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: missCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Missing Qty', border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: remarksCtrl,
                decoration: const InputDecoration(labelText: 'Condition / Remarks', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await context.read<ProcurementProvider>().confirmReceipt(widget.orderId, {
                'received_qty': int.tryParse(recvCtrl.text.trim()) ?? 0,
                'accepted_qty': int.tryParse(accCtrl.text.trim()) ?? 0,
                'damaged_qty': int.tryParse(dmgCtrl.text.trim()) ?? 0,
                'missing_qty': int.tryParse(missCtrl.text.trim()) ?? 0,
                'remarks': remarksCtrl.text.trim(),
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Confirm Receipt'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddShipmentDialog() async {
    final courierCtrl = TextEditingController();
    final trackCtrl = TextEditingController();
    final urlCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Shipment / Tracking'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: courierCtrl,
              decoration: const InputDecoration(labelText: 'Courier Provider', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: trackCtrl,
              decoration: const InputDecoration(labelText: 'Tracking / AWB Number', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(labelText: 'Tracking URL', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await context.read<ProcurementProvider>().addShipment(widget.orderId, {
                'courier_name': courierCtrl.text.trim(),
                'tracking_number': trackCtrl.text.trim(),
                'tracking_url': urlCtrl.text.trim(),
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pp = context.watch<ProcurementProvider>();
    final isAdmin = context.watch<AuthProvider>().isAdmin;
    final order = pp.activeOrder;

    return Scaffold(
      appBar: VaspAppBar(
        title: order?['title']?.toString() ?? widget.initialTitle,
        subtitle: order != null ? '${order['order_code']} • ${order['supplier_name']}' : 'Order Tracking',
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => pp.fetchOrderDetail(widget.orderId),
          ),
        ],
      ),
      body: pp.isLoading && order == null
          ? const Center(child: CircularProgressIndicator())
          : order == null
              ? const Center(child: Text('Order not found.'))
              : _buildBody(order, isAdmin),
    );
  }

  Widget _buildBody(Map<String, dynamic> order, bool isAdmin) {
    final items = (order['items'] as List<dynamic>? ?? []);
    final allocs = (order['allocations'] as List<dynamic>? ?? []);
    final shipments = (order['shipments'] as List<dynamic>? ?? []);
    final receipts = (order['receipts'] as List<dynamic>? ?? []);
    final etaRevs = (order['deliveryRevisions'] as List<dynamic>? ?? []);
    final activities = (order['activities'] as List<dynamic>? ?? []);
    final reimbursements = (order['reimbursements'] as List<dynamic>? ?? []);
    final eligibleReimbPaise = (order['eligible_reimbursement_paise'] ?? 0) as int;
    final currStageIdx = _orderStages.indexOf(order['order_status']?.toString() ?? 'ORDERED');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Header & Status Summary
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AppTheme.statusBadge(order['order_status']?.toString() ?? 'ORDERED'),
                    AppTheme.statusBadge(order['payment_status']?.toString() ?? 'UNPAID'),
                    AppTheme.statusBadge(order['invoice_status']?.toString() ?? 'NOT_AVAILABLE'),
                    AppTheme.statusBadge(order['delivery_health']?.toString() ?? 'ON_TRACK'),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Total: ${ProcurementProvider.formatInr(order['total_paise'])}',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text('Ordered by: ${order['orderedBy']?['name'] ?? '-'} • Placed: ${_fmtDate(order['order_date'])}'),
                Text('Original ETA: ${_fmtDate(order['original_eta'])} • Current ETA: ${_fmtDate(order['current_eta'])}'),
                Text('Payment Source: ${(order['payment_source'] ?? '').toString().replaceAll('_', ' ')}'),
                const SizedBox(height: 12),

                // Delivery Progress Bar
                Row(
                  children: _orderStages.asMap().entries.map((entry) {
                    final done = currStageIdx >= entry.key;
                    return Expanded(
                      child: Column(
                        children: [
                          Icon(
                            done ? Icons.check_circle : Icons.radio_button_unchecked,
                            size: 18,
                            color: done ? Colors.green.shade700 : Colors.grey.shade400,
                          ),
                          const SizedBox(height: 2),
                          Text(entry.value, style: const TextStyle(fontSize: 10)),
                        ],
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    DropdownButton<String>(
                      value: const [
                        'DRAFT',
                        'ORDERED',
                        'CONFIRMED',
                        'PROCESSING',
                        'SHIPPED',
                        'PARTIALLY_DELIVERED',
                        'DELIVERED',
                        'CANCELLED',
                        'RETURN_INITIATED',
                        'RETURNED'
                      ].contains(order['order_status'])
                          ? order['order_status'].toString()
                          : 'ORDERED',
                      items: const [
                        'DRAFT',
                        'ORDERED',
                        'CONFIRMED',
                        'PROCESSING',
                        'SHIPPED',
                        'PARTIALLY_DELIVERED',
                        'DELIVERED',
                        'CANCELLED',
                        'RETURN_INITIATED',
                        'RETURNED'
                      ]
                          .map((s) => DropdownMenuItem(value: s, child: Text(s.replaceAll('_', ' '))))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          context
                              .read<ProcurementProvider>()
                              .updateOrderStatus(widget.orderId, {'order_status': v});
                        }
                      },
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _showReviseEtaDialog(order),
                      icon: const Icon(Icons.edit_calendar, size: 16),
                      label: const Text('Revise ETA'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showAddShipmentDialog,
                      icon: const Icon(Icons.local_shipping_outlined, size: 16),
                      label: const Text('Add Tracking'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _showGoodsReceiptDialog,
                      icon: const Icon(Icons.inventory_2_outlined, size: 16),
                      label: const Text('Confirm Receipt'),
                    ),
                    if (isAdmin && order['invoice_status'] != 'VERIFIED')
                      FilledButton.icon(
                        onPressed: () => context
                            .read<ProcurementProvider>()
                            .updateOrderStatus(widget.orderId, {'invoice_status': 'VERIFIED'}),
                        icon: const Icon(Icons.verified_outlined, size: 16),
                        label: const Text('Verify Invoice'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Linked Reimbursement Action for Employee-Paid orders
        if (order['payment_source'] == 'EMPLOYEE_PAID')
          Card(
            color: Colors.blue.shade50,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long, color: AppTheme.brandAccent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Employee-Paid Order', style: TextStyle(fontWeight: FontWeight.bold)),
                        Text(
                          reimbursements.isEmpty
                              ? 'Eligible to claim: ${ProcurementProvider.formatInr(eligibleReimbPaise)}'
                              : 'Linked Claims: ${reimbursements.map((r) => '${r['claim_code']} (${r['status']})').join(', ')}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  if (eligibleReimbPaise > 0)
                    FilledButton(
                      onPressed: () async {
                        await CreateClaimSheet.show(
                          context,
                          linkedOrder: order,
                        );
                        if (mounted) {
                          context.read<ProcurementProvider>().fetchOrderDetail(widget.orderId);
                        }
                      },
                      child: const Text('Claim Reimbursement'),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),

        // Shipments
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Shipments & External Tracking', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (shipments.isEmpty)
                  const Text('No tracking details added yet.', style: TextStyle(color: Colors.grey))
                else
                  ...shipments.map((s) {
                    final url = (s['tracking_url'] ?? '').toString();
                    final awb = (s['tracking_number'] ?? '').toString();
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.local_shipping),
                      title: Text('${s['courier_name'] ?? 'Courier'} • $awb'),
                      subtitle: Text(url.isNotEmpty ? url : (s['latest_event'] ?? '')),
                      trailing: url.isNotEmpty || awb.isNotEmpty
                          ? IconButton(
                              tooltip: 'Copy Tracking Link/AWB',
                              icon: const Icon(Icons.copy),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: url.isNotEmpty ? url : awb));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Tracking details copied to clipboard.')),
                                );
                              },
                            )
                          : null,
                    );
                  }),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Project Allocations & Items
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Project Allocations', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ...allocs.map((a) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        a['project']?['name'] ?? 'General Organisational Resource',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        [
                          if (a['subProject'] != null) a['subProject']['name'],
                          if (a['module'] != null) a['module']['name'],
                        ].join(' / '),
                      ),
                      trailing: Text(ProcurementProvider.formatInr(a['allocated_paise'])),
                    )),
                if (items.isNotEmpty) ...[
                  const Divider(height: 20),
                  const Text('Ordered Items', style: TextStyle(fontWeight: FontWeight.bold)),
                  ...items.map((i) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${i['item_name']} × ${i['quantity']}'),
                        subtitle: Text(i['part_number']?.toString() ?? ''),
                        trailing: Text(ProcurementProvider.formatInr(i['line_total_paise'])),
                      )),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Goods Receipts & ETA Revisions
        if (receipts.isNotEmpty || etaRevs.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (receipts.isNotEmpty) ...[
                    const Text('Goods Receipt History', style: TextStyle(fontWeight: FontWeight.bold)),
                    ...receipts.map((r) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('Accepted: ${r['accepted_qty']} | Damaged: ${r['damaged_qty']} | Missing: ${r['missing_qty']}'),
                          subtitle: Text('By ${r['receivedBy']?['name'] ?? ''} • ${_fmtDate(r['received_date'])}'),
                        )),
                  ],
                  if (etaRevs.isNotEmpty) ...[
                    const Divider(),
                    const Text('Delivery Date Revisions', style: TextStyle(fontWeight: FontWeight.bold)),
                    ...etaRevs.map((rev) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${_fmtDate(rev['previous_eta'])} → ${_fmtDate(rev['revised_eta'])} (${rev['delay_days']}d)'),
                          subtitle: Text(rev['reason']?.toString() ?? ''),
                        )),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),

        // Activity Timeline
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Order Activity Timeline', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ...activities.map((act) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history, size: 16),
                      title: Text(act['description']?.toString() ?? ''),
                      subtitle: Text('${act['actor_name']} • ${_fmtDate(act['created_at'])}'),
                    )),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
