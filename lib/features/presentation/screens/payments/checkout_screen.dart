import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/features/presentation/screens/payments/payment_request.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// What is being bought.
class CheckoutArgs {
  final int? courseId;
  final int? bundleId;
  final String title;
  final double amount;

  const CheckoutArgs({
    this.courseId,
    this.bundleId,
    required this.title,
    required this.amount,
  }) : assert((courseId == null) != (bundleId == null));
}

/// Manual payment: send money to the shown number, then submit the
/// sender number + Transaction ID. An admin checks it and the course
/// unlocks automatically once approved.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key, required this.args});

  final CheckoutArgs args;

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  final _sender = TextEditingController();
  final _trx = TextEditingController();
  String? _methodId;
  bool _submitting = false;
  PaymentRequest? _pending;

  @override
  void initState() {
    super.initState();
    _loadPending();
  }

  Future<void> _loadPending() async {
    try {
      final p = await ref.read(paymentRepositoryProvider).pendingFor(
            courseId: widget.args.courseId,
            bundleId: widget.args.bundleId,
          );
      if (mounted) setState(() => _pending = p);
    } catch (_) {}
  }

  @override
  void dispose() {
    _sender.dispose();
    _trx.dispose();
    super.dispose();
  }

  Future<void> _submit(List<PaymentMethodInfo> methods) async {
    if (!_formKey.currentState!.validate()) return;
    final method = methods.firstWhere((m) => m.id == _methodId);
    setState(() => _submitting = true);
    try {
      await ref.read(paymentRepositoryProvider).submit(
            courseId: widget.args.courseId,
            bundleId: widget.args.bundleId,
            amount: widget.args.amount,
            method: method.id,
            senderNumber: _sender.text,
            trxId: _trx.text,
          );
      try {
        await Posthog().capture(eventName: 'payment_submitted', properties: {
          'title': widget.args.title,
          'amount': widget.args.amount,
          'method': method.id,
        });
      } catch (_) {}
      ref.invalidate(myPaymentsProvider);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Payment submitted'),
          content: const Text(
            'We\'re checking your payment. The course unlocks automatically '
            'once it\'s approved (usually within a few hours).',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
          ],
        ),
      );
      if (mounted) context.pushReplacement('/payments');
    } on PaymentException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider).value ?? AppConfig.defaults;
    final methods = config.paymentMethods;
    final amount = widget.args.amount.toStringAsFixed(0);
    _methodId ??= methods.isEmpty ? null : methods.first.id;
    final selected = methods.where((m) => m.id == _methodId).firstOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  title: Text(widget.args.title,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(widget.args.bundleId != null ? 'Bundle' : 'Course'),
                  trailing: Text('৳$amount',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w800, color: Colors.deepPurple)),
                ),
              ),
              if (_pending != null) ...[
                const SizedBox(height: 12),
                Card(
                  color: Colors.amber.shade50,
                  child: ListTile(
                    leading: const Icon(Icons.hourglass_top, color: Colors.orange),
                    title: const Text('A payment for this is already being checked'),
                    subtitle: Text('TrxID ${_pending!.trxId}'),
                    onTap: () => context.push('/payments'),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (methods.isEmpty)
                _HelpCard(whatsapp: config.supportWhatsapp, title: widget.args.title, amount: amount)
              else ...[
                const Text('1. Choose a payment method',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final m in methods)
                      ChoiceChip(
                        label: Text(m.name),
                        selected: m.id == _methodId,
                        onSelected: (_) => setState(() => _methodId = m.id),
                      ),
                  ],
                ),
                if (selected != null) ...[
                  const SizedBox(height: 16),
                  Text('2. "Send Money" ৳$amount to this ${selected.name} ${selected.type} number',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      title: SelectableText(selected.number,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1)),
                      trailing: IconButton(
                        tooltip: 'Copy',
                        icon: const Icon(Icons.copy),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: selected.number));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Number copied')),
                          );
                        },
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                const Text('3. Enter your payment details',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _sender,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Your number you sent from',
                    hintText: '01XXXXXXXXX',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final s = (v ?? '').replaceAll(RegExp(r'[\s-]'), '');
                    return RegExp(r'^(\+?88)?01[3-9]\d{8}$').hasMatch(s)
                        ? null
                        : 'Enter a valid Bangladeshi mobile number';
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _trx,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Transaction ID (TrxID)',
                    hintText: 'e.g. 9A7B6C5D4E',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final s = (v ?? '').trim();
                    return RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch(s)
                        ? null
                        : 'Enter the TrxID from your payment SMS';
                  },
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _submitting || _pending != null ? null : () => _submit(methods),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: _submitting
                      ? const SizedBox(
                          width: 20, height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('Submit payment'),
                ),
                const SizedBox(height: 16),
                _HelpCard(whatsapp: config.supportWhatsapp, title: widget.args.title, amount: amount),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HelpCard extends StatelessWidget {
  const _HelpCard({required this.whatsapp, required this.title, required this.amount});

  final String whatsapp;
  final String title;
  final String amount;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      icon: const Icon(Icons.support_agent),
      label: const Text('Need help? Message us on WhatsApp'),
      onPressed: () {
        final msg = Uri.encodeComponent('Hello, I want to enroll in $title. Price: ৳$amount');
        launchUrl(Uri.parse('https://wa.me/$whatsapp?text=$msg'),
            mode: LaunchMode.externalApplication);
      },
    );
  }
}
