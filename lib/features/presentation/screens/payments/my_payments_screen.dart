import 'package:easyedubd_app/features/presentation/screens/payments/payment_request.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Color paymentStatusColor(String status) => switch (status) {
      'approved' => Colors.green,
      'rejected' => Colors.red,
      _ => Colors.orange,
    };

String paymentStatusLabel(String status) => switch (status) {
      'approved' => 'Approved',
      'rejected' => 'Rejected',
      _ => 'Checking',
    };

/// The student's submitted payments and their status.
class MyPaymentsScreen extends ConsumerWidget {
  const MyPaymentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payments = ref.watch(myPaymentsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My Payments')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(myPaymentsProvider.future),
        child: payments.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [
            const SizedBox(height: 120),
            const Center(child: Text('Couldn\'t load payments.')),
            Center(
              child: TextButton(
                onPressed: () => ref.invalidate(myPaymentsProvider),
                child: const Text('Retry'),
              ),
            ),
          ]),
          data: (list) => list.isEmpty
              ? ListView(children: const [
                  SizedBox(height: 120),
                  Center(child: Text('No payments yet.')),
                ])
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final p = list[i];
                    final color = paymentStatusColor(p.status);
                    return Card(
                      child: ListTile(
                        title: Text(p.targetTitle ?? 'Course'),
                        subtitle: Text(
                          '৳${p.amount.toStringAsFixed(0)} · ${p.method} · TrxID ${p.trxId}'
                          '${p.adminNote?.isNotEmpty == true ? '\nNote: ${p.adminNote}' : ''}',
                        ),
                        isThreeLine: p.adminNote?.isNotEmpty == true,
                        trailing: Chip(
                          label: Text(paymentStatusLabel(p.status),
                              style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                          backgroundColor: color.withValues(alpha: 0.1),
                          side: BorderSide.none,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
