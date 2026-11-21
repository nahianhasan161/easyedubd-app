import 'package:easyedubd_app/features/presentation/screens/payments/my_payments_screen.dart';
import 'package:easyedubd_app/features/presentation/screens/payments/payment_request.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Admin: check manual payments against the bKash/Nagad statement, then
/// approve (enrollment is created on the server) or reject.
class AdminPaymentRequestsScreen extends ConsumerWidget {
  const AdminPaymentRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Payments'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Pending'),
            Tab(text: 'Approved'),
            Tab(text: 'Rejected'),
          ]),
        ),
        body: const TabBarView(children: [
          _PaymentList(status: 'pending'),
          _PaymentList(status: 'approved'),
          _PaymentList(status: 'rejected'),
        ]),
      ),
    );
  }
}

class _PaymentList extends ConsumerWidget {
  const _PaymentList({required this.status});
  final String status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(adminPaymentsProvider(status));
    return RefreshIndicator(
      onRefresh: () => ref.refresh(adminPaymentsProvider(status).future),
      child: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [
          const SizedBox(height: 120),
          Center(child: Text('Couldn\'t load: $e', textAlign: TextAlign.center)),
        ]),
        data: (list) => list.isEmpty
            ? ListView(children: const [
                SizedBox(height: 120),
                Center(child: Text('Nothing here.')),
              ])
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: list.length,
                itemBuilder: (_, i) => _PaymentCard(request: list[i]),
              ),
      ),
    );
  }
}

class _PaymentCard extends ConsumerStatefulWidget {
  const _PaymentCard({required this.request});
  final PaymentRequest request;

  @override
  ConsumerState<_PaymentCard> createState() => _PaymentCardState();
}

class _PaymentCardState extends ConsumerState<_PaymentCard> {
  bool _busy = false;

  Future<String?> _askNote(String title, {required bool required}) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: required ? 'Reason (shown to the student)' : 'Note (optional)',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (required && controller.text.trim().isEmpty) return;
              Navigator.pop(ctx, controller.text.trim());
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _act(bool approve) async {
    final note = await _askNote(
      approve ? 'Approve payment?' : 'Reject payment?',
      required: !approve,
    );
    if (note == null) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(paymentRepositoryProvider);
      if (approve) {
        await repo.approve(widget.request.id, note: note.isEmpty ? null : note);
      } else {
        await repo.reject(widget.request.id, note: note);
      }
      ref.invalidate(adminPaymentsProvider('pending'));
      ref.invalidate(adminPaymentsProvider(approve ? 'approved' : 'rejected'));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(approve ? 'Approved. Course unlocked.' : 'Rejected.'),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.request;
    final color = paymentStatusColor(p.status);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(p.targetTitle ?? 'Course',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              Text('৳${p.amount.toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ]),
            const SizedBox(height: 6),
            Text('${p.studentName ?? 'Student'} · ${p.studentPhone ?? '-'}'),
            const SizedBox(height: 4),
            Row(children: [
              Text('${p.method.toUpperCase()} from ${p.senderNumber}'),
            ]),
            Row(children: [
              const Text('TrxID: '),
              SelectableText(p.trxId, style: const TextStyle(fontWeight: FontWeight.w700)),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy, size: 16),
                onPressed: () => Clipboard.setData(ClipboardData(text: p.trxId)),
              ),
            ]),
            Text(
              '${p.createdAt.day}/${p.createdAt.month}/${p.createdAt.year} '
              '${p.createdAt.hour.toString().padLeft(2, '0')}:${p.createdAt.minute.toString().padLeft(2, '0')}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            if (p.adminNote?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Note: ${p.adminNote}', style: TextStyle(color: color)),
              ),
            if (p.isPending) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => _act(false),
                    style: TextButton.styleFrom(foregroundColor: Colors.red),
                    child: const Text('Reject'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : () => _act(true),
                    child: _busy
                        ? const SizedBox(
                            width: 16, height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Approve'),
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
