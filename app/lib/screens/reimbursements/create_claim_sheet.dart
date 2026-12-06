import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/projects_provider.dart';
import '../../providers/reimbursements_provider.dart';

class CreateClaimSheet extends StatefulWidget {
  final Map<String, dynamic>? linkedOrder;

  const CreateClaimSheet({super.key, this.linkedOrder});

  static Future<bool?> show(BuildContext context, {Map<String, dynamic>? linkedOrder}) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => CreateClaimSheet(linkedOrder: linkedOrder),
    );
  }

  @override
  State<CreateClaimSheet> createState() => _CreateClaimSheetState();
}

class _CreateClaimSheetState extends State<CreateClaimSheet> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _txRefCtrl = TextEditingController();
  final _noDocReasonCtrl = TextEditingController();

  DateTime _expenseDate = DateTime.now();
  String? _categoryId;
  String? _projectId;
  String? _subProjectId;
  String _paymentMethod = 'UPI';
  bool _multiItem = false;
  bool _submitting = false;

  final List<Map<String, TextEditingController>> _items = [];

  @override
  void initState() {
    super.initState();
    final ord = widget.linkedOrder;
    if (ord != null) {
      _titleCtrl.text = 'Reimbursement: ${ord['title']} (${ord['order_code']})';
      _descCtrl.text = 'Supplier: ${ord['supplier_name']}';
      final eligPaise = (ord['eligible_reimbursement_paise'] ?? ord['total_paise'] ?? 0) as num;
      _amountCtrl.text = (eligPaise / 100.0).toStringAsFixed(2);
      _txRefCtrl.text = ord['payment_reference']?.toString() ?? '';
      final allocs = ord['allocations'] as List<dynamic>? ?? [];
      if (allocs.isNotEmpty) {
        _projectId = allocs.first['project_id']?.toString();
        _subProjectId = allocs.first['sub_project_id']?.toString();
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ReimbursementsProvider>().fetchCategories();
      final pp = context.read<ProjectsProvider>();
      if (pp.projects.isEmpty) pp.fetchProjects();
    });
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _amountCtrl.dispose();
    _txRefCtrl.dispose();
    _noDocReasonCtrl.dispose();
    for (final m in _items) {
      for (final c in m.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  void _addItem() {
    setState(() {
      _items.add({
        'desc': TextEditingController(),
        'amount': TextEditingController(),
      });
    });
  }

  Future<void> _submit({required bool isDraft}) async {
    if (_titleCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Expense title is required.')),
      );
      return;
    }

    final itemPayload = _multiItem
        ? _items
            .where((m) => m['desc']!.text.trim().isNotEmpty)
            .map((m) => {
                  'description': m['desc']!.text.trim(),
                  'amount': double.tryParse(m['amount']!.text.trim()) ?? 0.0,
                  'category_id': _categoryId,
                  'expense_date': _expenseDate.toIso8601String(),
                })
            .toList()
        : <Map<String, dynamic>>[];

    final total = _multiItem
        ? itemPayload.fold<double>(0.0, (s, i) => s + ((i['amount'] as num).toDouble()))
        : (double.tryParse(_amountCtrl.text.trim()) ?? 0.0);

    if (total <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Amount must be greater than zero.')),
      );
      return;
    }

    setState(() => _submitting = true);
    final rp = context.read<ReimbursementsProvider>();
    final ok = await rp.createClaim({
      'title': _titleCtrl.text.trim(),
      'description': _descCtrl.text.trim(),
      'expense_date': _expenseDate.toIso8601String(),
      'amount': total,
      'payment_method': _paymentMethod,
      'transaction_ref': _txRefCtrl.text.trim(),
      'linked_order_id': widget.linkedOrder?['id'],
      'category_id': _categoryId,
      'project_id': _projectId,
      'sub_project_id': _subProjectId,
      'scope_type': _subProjectId != null
          ? 'SUB_PROJECT'
          : (_projectId != null ? 'PROJECT' : 'GENERAL'),
      'no_doc_reason': _noDocReasonCtrl.text.trim(),
      'items': itemPayload,
      'is_draft': isDraft,
    });

    if (!mounted) return;
    setState(() => _submitting = false);
    if (ok) {
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(rp.errorMessage ?? 'Failed to save reimbursement claim.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = context.watch<ReimbursementsProvider>().categories;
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
                const Icon(Icons.receipt_long_outlined),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('New Reimbursement Request', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(labelText: 'Expense Title *', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    initialValue: _categoryId,
                    decoration: const InputDecoration(labelText: 'Expense Category', border: OutlineInputBorder()),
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
                        initialDate: _expenseDate,
                        firstDate: DateTime(2024),
                        lastDate: DateTime.now(),
                      );
                      if (p != null) setState(() => _expenseDate = p);
                    },
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(DateFormat('dd MMM yyyy').format(_expenseDate)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (widget.linkedOrder == null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Multiple Expense Entries (Consolidated Claim)', style: TextStyle(fontSize: 13)),
                value: _multiItem,
                onChanged: (v) {
                  setState(() {
                    _multiItem = v;
                    if (_multiItem && _items.isEmpty) _addItem();
                  });
                },
              ),
            if (!_multiItem)
              TextField(
                controller: _amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Amount (₹) *', border: OutlineInputBorder()),
              )
            else ...[
              ..._items.map((m) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: m['desc'],
                            decoration: const InputDecoration(labelText: 'Expense Item', isDense: true, border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: m['amount'],
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: '₹', isDense: true, border: OutlineInputBorder()),
                          ),
                        ),
                      ],
                    ),
                  )),
              TextButton.icon(onPressed: _addItem, icon: const Icon(Icons.add), label: const Text('Add Expense Entry')),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _paymentMethod,
                    decoration: const InputDecoration(labelText: 'Payment Method', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                      DropdownMenuItem(value: 'CARD', child: Text('Card')),
                      DropdownMenuItem(value: 'BANK_TRANSFER', child: Text('Bank Transfer')),
                      DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _paymentMethod = v);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _txRefCtrl,
                    decoration: const InputDecoration(labelText: 'Transaction Ref #', border: OutlineInputBorder()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String?>(
              initialValue: _projectId,
              decoration: const InputDecoration(labelText: 'Project Association', border: OutlineInputBorder()),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('General Organisational Expense')),
                ...projects.map((p) => DropdownMenuItem<String?>(
                      value: p['id']?.toString(),
                      child: Text(p['name']?.toString() ?? ''),
                    )),
              ],
              onChanged: (v) => setState(() {
                _projectId = v;
                _subProjectId = null;
              }),
            ),
            if (subs.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                initialValue: _subProjectId,
                decoration: const InputDecoration(labelText: 'Sub-Project (Optional)', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Parent Project Level')),
                  ...subs.map((s) => DropdownMenuItem<String?>(
                        value: s['id']?.toString(),
                        child: Text(s['name']?.toString() ?? ''),
                      )),
                ],
                onChanged: (v) => setState(() => _subProjectId = v),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _descCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Description / Remarks', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _submitting ? null : () => _submit(isDraft: true),
                    child: const Text('Save Draft'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: _submitting ? null : () => _submit(isDraft: false),
                    icon: const Icon(Icons.send),
                    label: Text(_submitting ? 'Submitting...' : 'Submit Claim'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
