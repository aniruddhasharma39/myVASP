import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/procurement_provider.dart';
import '../../providers/projects_provider.dart';

class CreateOrderSheet extends StatefulWidget {
  final String? initialProjectId;
  final String? initialSubProjectId;

  const CreateOrderSheet({
    super.key,
    this.initialProjectId,
    this.initialSubProjectId,
  });

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    String? projectId,
    String? subProjectId,
  }) {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => CreateOrderSheet(
        initialProjectId: projectId,
        initialSubProjectId: subProjectId,
      ),
    );
  }

  @override
  State<CreateOrderSheet> createState() => _CreateOrderSheetState();
}

class _CreateOrderSheetState extends State<CreateOrderSheet> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _supplierCtrl = TextEditingController();
  final _websiteCtrl = TextEditingController();
  final _extRefCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  final _courierCtrl = TextEditingController();
  final _trackingNoCtrl = TextEditingController();
  final _trackingUrlCtrl = TextEditingController();
  final _invoiceNoCtrl = TextEditingController();
  final _payRefCtrl = TextEditingController();

  String? _categoryId;
  String _scopeType = 'GENERAL';
  String? _projectId;
  String? _subProjectId;
  String? _moduleId;
  String _paymentSource = 'COMPANY_PAID';
  String _paymentStatus = 'UNPAID';
  DateTime? _etaDate;
  bool _quickMode = true;
  bool _submitting = false;

  final List<Map<String, TextEditingController>> _itemCtrls = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialProjectId != null) {
      _projectId = widget.initialProjectId;
      _scopeType = widget.initialSubProjectId != null ? 'SUB_PROJECT' : 'PROJECT';
      _subProjectId = widget.initialSubProjectId;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ProcurementProvider>().fetchCategories();
      final pp = context.read<ProjectsProvider>();
      if (pp.projects.isEmpty) pp.fetchProjects();
    });
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _supplierCtrl.dispose();
    _websiteCtrl.dispose();
    _extRefCtrl.dispose();
    _totalCtrl.dispose();
    _courierCtrl.dispose();
    _trackingNoCtrl.dispose();
    _trackingUrlCtrl.dispose();
    _invoiceNoCtrl.dispose();
    _payRefCtrl.dispose();
    for (final m in _itemCtrls) {
      for (final c in m.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  void _addItemRow() {
    setState(() {
      _itemCtrls.add({
        'name': TextEditingController(),
        'part': TextEditingController(),
        'qty': TextEditingController(text: '1'),
        'price': TextEditingController(text: '0'),
      });
    });
  }

  double _computedTotal() {
    if (_quickMode || _itemCtrls.isEmpty) {
      return double.tryParse(_totalCtrl.text.trim()) ?? 0.0;
    }
    double sum = 0;
    for (final m in _itemCtrls) {
      final q = int.tryParse(m['qty']!.text.trim()) ?? 1;
      final p = double.tryParse(m['price']!.text.trim()) ?? 0.0;
      sum += q * p;
    }
    return sum;
  }

  Future<void> _submit() async {
    if (_titleCtrl.text.trim().isEmpty || _supplierCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Order title and supplier name are required.')),
      );
      return;
    }
    final total = _computedTotal();
    if (total <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Order amount must be greater than zero.')),
      );
      return;
    }

    setState(() => _submitting = true);
    final items = _quickMode
        ? <Map<String, dynamic>>[]
        : _itemCtrls
            .where((m) => m['name']!.text.trim().isNotEmpty)
            .map((m) => {
                  'item_name': m['name']!.text.trim(),
                  'part_number': m['part']!.text.trim(),
                  'quantity': int.tryParse(m['qty']!.text.trim()) ?? 1,
                  'unit_price': double.tryParse(m['price']!.text.trim()) ?? 0.0,
                })
            .toList();

    final allocations = [
      {
        'scope_type': _scopeType,
        'project_id': _scopeType == 'GENERAL' ? null : _projectId,
        'sub_project_id': (_scopeType == 'SUB_PROJECT' || _scopeType == 'MODULE') ? _subProjectId : null,
        'module_id': _scopeType == 'MODULE' ? _moduleId : null,
        'allocated_amount': total,
      }
    ];

    final proc = context.read<ProcurementProvider>();
    final created = await proc.createOrder({
      'title': _titleCtrl.text.trim(),
      'description': _descCtrl.text.trim(),
      'supplier_name': _supplierCtrl.text.trim(),
      'supplier_website': _websiteCtrl.text.trim(),
      'external_order_ref': _extRefCtrl.text.trim(),
      'category_id': _categoryId,
      'estimated_delivery_date': _etaDate?.toIso8601String(),
      'total_amount': total,
      'items': items,
      'allocations': allocations,
      'courier_name': _courierCtrl.text.trim(),
      'tracking_number': _trackingNoCtrl.text.trim(),
      'tracking_url': _trackingUrlCtrl.text.trim(),
      'payment_source': _paymentSource,
      'payment_status': _paymentStatus,
      'payment_reference': _payRefCtrl.text.trim(),
      'invoice_number': _invoiceNoCtrl.text.trim(),
    });

    if (!mounted) return;
    setState(() => _submitting = false);

    if (created != null) {
      Navigator.pop(context, created);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(proc.errorMessage ?? 'Failed to record order.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = context.watch<ProcurementProvider>().categories;
    final projects = context.watch<ProjectsProvider>().projects;
    final selectedProject = _projectId == null
        ? null
        : projects.cast<Map<String, dynamic>?>().firstWhere(
              (p) => p?['id'] == _projectId,
              orElse: () => null,
            );
    final subs = (selectedProject?['subProjects'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final selectedSub = _subProjectId == null
        ? null
        : subs.cast<Map<String, dynamic>?>().firstWhere(
              (s) => s?['id'] == _subProjectId,
              orElse: () => null,
            );
    final mods = (selectedSub?['modules'] as List<dynamic>? ?? [])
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
                const Icon(Icons.shopping_cart_checkout),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Record New Order', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 12),

            // Section A: Basic Info
            const Text('A. Basic Order Information', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(labelText: 'Order Title *', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _supplierCtrl,
                    decoration: const InputDecoration(labelText: 'Supplier / Vendor *', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _extRefCtrl,
                    decoration: const InputDecoration(labelText: 'Supplier Order Ref', border: OutlineInputBorder()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    initialValue: _categoryId,
                    decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Select Category')),
                      ...cats.map((c) => DropdownMenuItem<String?>(
                            value: c['id']?.toString(),
                            child: Text(c['name']?.toString() ?? ''),
                          )),
                    ],
                    onChanged: (v) => setState(() => _categoryId = v),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final p = await showDatePicker(
                        context: context,
                        initialDate: _etaDate ?? DateTime.now().add(const Duration(days: 5)),
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2035),
                      );
                      if (p != null) setState(() => _etaDate = p);
                    },
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(
                      _etaDate == null ? 'Est. Delivery' : DateFormat('dd MMM yyyy').format(_etaDate!),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Section B: Ordered Items
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('B. Items & Amount (INR)', style: TextStyle(fontWeight: FontWeight.bold)),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Quick')),
                    ButtonSegment(value: false, label: Text('Line Items')),
                  ],
                  selected: {_quickMode},
                  onSelectionChanged: (s) {
                    setState(() {
                      _quickMode = s.first;
                      if (!_quickMode && _itemCtrls.isEmpty) _addItemRow();
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_quickMode)
              TextField(
                controller: _totalCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Total Order Amount (₹) *',
                  border: OutlineInputBorder(),
                ),
              )
            else ...[
              ..._itemCtrls.asMap().entries.map((entry) {
                final m = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: m['name'],
                          decoration: const InputDecoration(labelText: 'Item', isDense: true, border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: m['qty'],
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Qty', isDense: true, border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: m['price'],
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Unit ₹', isDense: true, border: OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              TextButton.icon(
                onPressed: _addItemRow,
                icon: const Icon(Icons.add),
                label: const Text('Add Line Item'),
              ),
            ],
            const SizedBox(height: 12),

            // Section C: Project Association
            const Text('C. Project Association', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _scopeType,
              decoration: const InputDecoration(labelText: 'Allocation Scope', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'GENERAL', child: Text('General Organisational Resource')),
                DropdownMenuItem(value: 'PROJECT', child: Text('Parent Project')),
                DropdownMenuItem(value: 'SUB_PROJECT', child: Text('Sub-Project')),
                DropdownMenuItem(value: 'MODULE', child: Text('Project Module')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _scopeType = v);
              },
            ),
            if (_scopeType != 'GENERAL') ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: _projectId,
                decoration: const InputDecoration(labelText: 'Parent Project', border: OutlineInputBorder()),
                items: projects
                    .map((p) => DropdownMenuItem<String?>(
                          value: p['id']?.toString(),
                          child: Text(p['name']?.toString() ?? ''),
                        ))
                    .toList(),
                onChanged: (v) => setState(() {
                  _projectId = v;
                  _subProjectId = null;
                  _moduleId = null;
                }),
              ),
            ],
            if ((_scopeType == 'SUB_PROJECT' || _scopeType == 'MODULE') && subs.isNotEmpty) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: _subProjectId,
                decoration: const InputDecoration(labelText: 'Sub-Project', border: OutlineInputBorder()),
                items: subs
                    .map((s) => DropdownMenuItem<String?>(
                          value: s['id']?.toString(),
                          child: Text(s['name']?.toString() ?? ''),
                        ))
                    .toList(),
                onChanged: (v) => setState(() {
                  _subProjectId = v;
                  _moduleId = null;
                }),
              ),
            ],
            if (_scopeType == 'MODULE' && mods.isNotEmpty) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: _moduleId,
                decoration: const InputDecoration(labelText: 'Module', border: OutlineInputBorder()),
                items: mods
                    .map((m) => DropdownMenuItem<String?>(
                          value: m['id']?.toString(),
                          child: Text(m['name']?.toString() ?? ''),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _moduleId = v),
              ),
            ],
            const SizedBox(height: 12),

            // Section D & E: Billing & Tracking
            const Text('D. Payment & Tracking', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _paymentSource,
                    decoration: const InputDecoration(labelText: 'Payment Source', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'COMPANY_PAID', child: Text('Company Paid')),
                      DropdownMenuItem(value: 'EMPLOYEE_PAID', child: Text('Employee Paid')),
                      DropdownMenuItem(value: 'COMPANY_ADVANCE', child: Text('Company Advance')),
                      DropdownMenuItem(value: 'CREDIT_PURCHASE', child: Text('Credit Purchase')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _paymentSource = v;
                          if (v == 'EMPLOYEE_PAID') _paymentStatus = 'PAID';
                        });
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _invoiceNoCtrl,
                    decoration: const InputDecoration(labelText: 'Invoice #', border: OutlineInputBorder()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _courierCtrl,
                    decoration: const InputDecoration(labelText: 'Courier', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _trackingNoCtrl,
                    decoration: const InputDecoration(labelText: 'Tracking / AWB #', border: OutlineInputBorder()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _trackingUrlCtrl,
              decoration: const InputDecoration(labelText: 'External Tracking URL', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _submitting ? null : _submit,
                icon: const Icon(Icons.save),
                label: Text(_submitting ? 'Saving Order...' : 'Save Order'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
