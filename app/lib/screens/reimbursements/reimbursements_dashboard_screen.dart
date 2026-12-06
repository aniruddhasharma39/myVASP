import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/procurement_provider.dart';
import '../../providers/reimbursements_provider.dart';
import '../../theme/app_theme.dart';
import 'create_claim_sheet.dart';

class ReimbursementsDashboardScreen extends StatefulWidget {
  const ReimbursementsDashboardScreen({super.key});

  @override
  State<ReimbursementsDashboardScreen> createState() => _ReimbursementsDashboardScreenState();
}

class _ReimbursementsDashboardScreenState extends State<ReimbursementsDashboardScreen> {
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final isAdmin = context.read<AuthProvider>().isAdmin;
    final rp = context.read<ReimbursementsProvider>();
    if (isAdmin) {
      await rp.fetchAdminSummary();
    } else {
      await rp.fetchClaims();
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

  Future<void> _showReviewDialog(Map<String, dynamic> claim, String action) async {
    final reasonCtrl = TextEditingController();
    final amtCtrl = TextEditingController(
      text: ((claim['requested_paise'] ?? 0) / 100.0).toStringAsFixed(2),
    );

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${action.replaceAll('_', ' ')} — ${claim['claim_code']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (action == 'PARTIAL_APPROVE') ...[
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Approved Amount (₹) *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: action == 'APPROVE' ? 'Review Note (Optional)' : 'Mandatory Reason *',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (action != 'APPROVE' && reasonCtrl.text.trim().isEmpty) return;
              final rp = context.read<ReimbursementsProvider>();
              await rp.reviewClaim(
                claim['id'].toString(),
                action: action,
                approvedAmount: action == 'PARTIAL_APPROVE' ? double.tryParse(amtCtrl.text.trim()) : null,
                reason: reasonCtrl.text.trim(),
              );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSettlementDialog(Map<String, dynamic> empGroup) async {
    final claims = (empGroup['claims'] as List<dynamic>? ?? [])
        .map((c) => Map<String, dynamic>.from(c as Map))
        .where((c) => ((c['approved_paise'] ?? 0) as int) > ((c['settled_paise'] ?? 0) as int))
        .toList();

    if (claims.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No unpaid approved claims for this employee.')),
      );
      return;
    }

    final txRefCtrl = TextEditingController();
    final remarksCtrl = TextEditingController();
    String method = 'UPI';
    final selectedClaimIds = claims.map((c) => c['id'].toString()).toSet();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          int totalPaise = 0;
          for (final c in claims) {
            if (selectedClaimIds.contains(c['id'].toString())) {
              totalPaise += ((c['approved_paise'] ?? 0) as int) - ((c['settled_paise'] ?? 0) as int);
            }
          }
          return AlertDialog(
            title: Text('Settle Reimbursements — ${empGroup['employee_name']}'),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Payable: ${ProcurementProvider.formatInr(totalPaise)}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),
                    ...claims.map((c) {
                      final id = c['id'].toString();
                      final unpaid = ((c['approved_paise'] ?? 0) as int) - ((c['settled_paise'] ?? 0) as int);
                      return CheckboxListTile(
                        dense: true,
                        value: selectedClaimIds.contains(id),
                        title: Text('${c['claim_code']} • ${c['title']}'),
                        subtitle: Text('Payable: ${ProcurementProvider.formatInr(unpaid)}'),
                        onChanged: (v) => setD(() {
                          if (v == true) {
                            selectedClaimIds.add(id);
                          } else {
                            selectedClaimIds.remove(id);
                          }
                        }),
                      );
                    }),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: method,
                      decoration: const InputDecoration(labelText: 'Payment Method', border: OutlineInputBorder()),
                      items: const [
                        DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                        DropdownMenuItem(value: 'NEFT_IMPS', child: Text('NEFT / IMPS')),
                        DropdownMenuItem(value: 'BANK_TRANSFER', child: Text('Bank Transfer')),
                        DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                      ],
                      onChanged: (v) {
                        if (v != null) setD(() => method = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: txRefCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Bank / UPI Transaction Reference *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: remarksCtrl,
                      decoration: const InputDecoration(labelText: 'Settlement Remarks', border: OutlineInputBorder()),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (txRefCtrl.text.trim().isEmpty || selectedClaimIds.isEmpty) return;
                  final allocations = claims
                      .where((c) => selectedClaimIds.contains(c['id'].toString()))
                      .map((c) {
                    final unpaid = ((c['approved_paise'] ?? 0) as int) - ((c['settled_paise'] ?? 0) as int);
                    return {'request_id': c['id'], 'amount': unpaid / 100.0};
                  }).toList();

                  final ok = await context.read<ReimbursementsProvider>().createSettlement({
                    'employee_id': empGroup['employee_id'],
                    'payment_method': method,
                    'transaction_ref': txRefCtrl.text.trim(),
                    'remarks': remarksCtrl.text.trim(),
                    'allocations': allocations,
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted && ok) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Consolidated settlement recorded!')),
                    );
                  }
                },
                child: const Text('Record Payment'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _statPill(String label, String value, Color color) {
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
    final rp = context.watch<ReimbursementsProvider>();
    final isAdmin = context.watch<AuthProvider>().isAdmin;
    final claims = rp.claims;

    if (isAdmin) {
      return _buildAdminView(rp);
    }

    int totalClaimed = 0;
    int pendingPaise = 0;
    int approvedUnpaid = 0;
    int settledPaise = 0;
    for (final c in claims) {
      totalClaimed += (c['requested_paise'] ?? 0) as int;
      if (['SUBMITTED', 'UNDER_REVIEW', 'CLARIFICATION_REQUIRED', 'RESUBMITTED'].contains(c['status'])) {
        pendingPaise += (c['requested_paise'] ?? 0) as int;
      }
      approvedUnpaid += ((c['approved_paise'] ?? 0) as int) - ((c['settled_paise'] ?? 0) as int);
      settledPaise += (c['settled_paise'] ?? 0) as int;
    }

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final ok = await CreateClaimSheet.show(context);
          if (ok == true && mounted) _load();
        },
        icon: const Icon(Icons.add),
        label: const Text('New Claim'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _statPill('Claimed', ProcurementProvider.formatInr(totalClaimed), AppTheme.brandAccent),
                _statPill('Pending Approval', ProcurementProvider.formatInr(pendingPaise), Colors.amber.shade800),
                _statPill('Approved Unpaid', ProcurementProvider.formatInr(approvedUnpaid), Colors.deepPurple),
                _statPill('Reimbursed', ProcurementProvider.formatInr(settledPaise), Colors.green.shade700),
              ],
            ),
            const SizedBox(height: 16),
            if (rp.isLoading && claims.isEmpty)
              const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
            else if (claims.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(child: Text('No reimbursement requests yet. Click "New Claim" to submit one.')),
                ),
              )
            else
              ...claims.map((c) => _buildClaimCard(c, isAdmin: false)),
            const SizedBox(height: 72),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminView(ReimbursementsProvider rp) {
    final summary = rp.adminSummary?['summary'] as Map<String, dynamic>? ?? {};
    final employees = (rp.adminSummary?['employees'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return Scaffold(
      floatingActionButton: _selectedIds.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () async {
                final ok = await rp.bulkApprove(_selectedIds.toList());
                if (mounted && ok) {
                  setState(() => _selectedIds.clear());
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Selected claims approved!')),
                  );
                }
              },
              icon: const Icon(Icons.done_all),
              label: Text('Approve (${_selectedIds.length})'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _statPill('Total Claims', '${summary['total_claims'] ?? 0}', AppTheme.brandAccent),
                _statPill('Requested', ProcurementProvider.formatInr(summary['total_requested_paise']), Colors.indigo),
                _statPill('Pending Approval', ProcurementProvider.formatInr(summary['pending_approval_paise']), Colors.amber.shade800),
                _statPill('Payable (Unpaid)', ProcurementProvider.formatInr(summary['approved_unpaid_paise']), Colors.deepOrange),
                _statPill('Reimbursed', ProcurementProvider.formatInr(summary['total_reimbursed_paise']), Colors.green.shade700),
              ],
            ),
            const SizedBox(height: 16),
            const Text('Employee-Wise Reimbursements', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            if (rp.isLoading && employees.isEmpty)
              const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
            else if (employees.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(child: Text('No reimbursement requests submitted yet.')),
                ),
              )
            else
              ...employees.map((emp) {
                final empClaims = (emp['claims'] as List<dynamic>? ?? [])
                    .map((c) => Map<String, dynamic>.from(c as Map))
                    .toList();
                final payable = (emp['outstanding_payable_paise'] ?? 0) as int;

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ExpansionTile(
                    initiallyExpanded: true,
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            emp['employee_name']?.toString() ?? 'Employee',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (payable > 0)
                          FilledButton.tonalIcon(
                            onPressed: () => _showSettlementDialog(emp),
                            icon: const Icon(Icons.payments_outlined, size: 16),
                            label: Text('Settle ${ProcurementProvider.formatInr(payable)}'),
                          ),
                      ],
                    ),
                    subtitle: Text(
                      'Claims: ${emp['request_count']} • Claimed: ${ProcurementProvider.formatInr(emp['total_claimed_paise'])} • Pending: ${ProcurementProvider.formatInr(emp['pending_approval_paise'])} • Settled: ${ProcurementProvider.formatInr(emp['settled_paise'])}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    children: empClaims.map((c) => _buildClaimCard(c, isAdmin: true)).toList(),
                  ),
                );
              }),
            const SizedBox(height: 72),
          ],
        ),
      ),
    );
  }

  Widget _buildClaimCard(Map<String, dynamic> c, {required bool isAdmin}) {
    final id = c['id'].toString();
    final status = c['status']?.toString() ?? 'SUBMITTED';
    final canApprove = isAdmin && ['SUBMITTED', 'UNDER_REVIEW', 'RESUBMITTED'].contains(status);
    final settlements = (c['settlementAllocations'] as List<dynamic>? ?? []);

    return Card(
      elevation: 0.5,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (canApprove)
                  Checkbox(
                    value: _selectedIds.contains(id),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _selectedIds.add(id);
                      } else {
                        _selectedIds.remove(id);
                      }
                    }),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${c['claim_code']} • ${c['title']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        'Date: ${_fmtDate(c['expense_date'])} • ${c['project']?['name'] ?? 'General'} • Requested: ${ProcurementProvider.formatInr(c['requested_paise'])}',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ),
                AppTheme.statusBadge(status, compact: true),
              ],
            ),
            if ((c['review_reason'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Review Note: ${c['review_reason']}', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            ],
            if (settlements.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Settled: ${ProcurementProvider.formatInr(c['settled_paise'])} (Ref: ${settlements.first['settlement']?['transaction_ref'] ?? ''})',
                style: TextStyle(fontSize: 12, color: Colors.green.shade700, fontWeight: FontWeight.w600),
              ),
            ],
            if (canApprove) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: () => _showReviewDialog(c, 'APPROVE'),
                    child: const Text('Approve'),
                  ),
                  OutlinedButton(
                    onPressed: () => _showReviewDialog(c, 'PARTIAL_APPROVE'),
                    child: const Text('Partial'),
                  ),
                  OutlinedButton(
                    onPressed: () => _showReviewDialog(c, 'CLARIFICATION'),
                    child: const Text('Clarify'),
                  ),
                  TextButton(
                    onPressed: () => _showReviewDialog(c, 'REJECT'),
                    child: Text('Reject', style: TextStyle(color: Colors.red.shade700)),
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
