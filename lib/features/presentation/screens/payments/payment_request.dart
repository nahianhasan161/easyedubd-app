import 'dart:async';

import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A manual payment (bKash / Nagad "Send Money" + TrxID) waiting for an
/// admin. Approving it creates the enrollment on the server
/// (`approve_payment_request`, migration 0011).
class PaymentRequest {
  final int id;
  final String profileId;
  final int? courseId;
  final int? bundleId;
  final double amount;
  final String method;
  final String senderNumber;
  final String trxId;
  final String status; // pending | approved | rejected
  final String? adminNote;
  final DateTime createdAt;

  // Joined for display (admin list).
  final String? targetTitle;
  final String? studentName;
  final String? studentPhone;

  const PaymentRequest({
    required this.id,
    required this.profileId,
    this.courseId,
    this.bundleId,
    required this.amount,
    required this.method,
    required this.senderNumber,
    required this.trxId,
    required this.status,
    this.adminNote,
    required this.createdAt,
    this.targetTitle,
    this.studentName,
    this.studentPhone,
  });

  factory PaymentRequest.fromJson(Map<String, dynamic> json) {
    final course = json['course'];
    final bundle = json['bundle'];
    final profile = json['profile'];
    return PaymentRequest(
      id: (json['id'] as num).toInt(),
      profileId: json['profile_id'] as String,
      courseId: (json['course_id'] as num?)?.toInt(),
      bundleId: (json['bundle_id'] as num?)?.toInt(),
      amount: (json['amount'] as num).toDouble(),
      method: (json['method'] ?? '').toString(),
      senderNumber: (json['sender_number'] ?? '').toString(),
      trxId: (json['trx_id'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      adminNote: json['admin_note'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      targetTitle: course is Map
          ? course['title'] as String?
          : bundle is Map
              ? bundle['title'] as String?
              : null,
      studentName: profile is Map ? profile['full_name'] as String? : null,
      studentPhone: profile is Map ? profile['phone'] as String? : null,
    );
  }

  bool get isPending => status == 'pending';
}

class PaymentException implements Exception {
  final String message;
  const PaymentException(this.message);
  @override
  String toString() => message;
}

class PaymentRepository {
  PaymentRepository(this._supabase);
  final SupabaseClient _supabase;

  static const _select =
      '*, course:course_id(title), bundle:bundle_id(title)';

  Future<void> submit({
    int? courseId,
    int? bundleId,
    required double amount,
    required String method,
    required String senderNumber,
    required String trxId,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw const PaymentException('Please sign in again.');
    try {
      await _supabase.from('payment_request').insert({
        'profile_id': userId,
        'course_id': courseId,
        'bundle_id': bundleId,
        'amount': amount,
        'method': method,
        'sender_number': senderNumber.trim(),
        'trx_id': trxId.trim().toUpperCase(),
      }).timeout(const Duration(seconds: 10));
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        throw const PaymentException(
            'This Transaction ID was already submitted.');
      }
      throw const PaymentException('Couldn\'t submit. Please try again.');
    } on TimeoutException {
      throw const PaymentException('No internet connection. Try again.');
    }
  }

  Future<List<PaymentRequest>> mine() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return const [];
    final rows = await _supabase
        .from('payment_request')
        .select(_select)
        .eq('profile_id', userId)
        .order('created_at', ascending: false)
        .timeout(const Duration(seconds: 8));
    return rows.map(PaymentRequest.fromJson).toList();
  }

  /// Pending request for a course/bundle, if any (to avoid duplicates).
  Future<PaymentRequest?> pendingFor({int? courseId, int? bundleId}) async {
    final list = await mine();
    return list
        .where((p) =>
            p.isPending &&
            ((courseId != null && p.courseId == courseId) ||
                (bundleId != null && p.bundleId == bundleId)))
        .firstOrNull;
  }

  // ---- admin ----
  Future<List<PaymentRequest>> forAdmin(String status) async {
    final rows = await _supabase
        .from('payment_request')
        .select(_select)
        .eq('status', status)
        .order('created_at', ascending: status != 'pending')
        .limit(200)
        .timeout(const Duration(seconds: 8));
    final list = rows.map(PaymentRequest.fromJson).toList();
    // profile_id references auth.users, so join profiles separately.
    final ids = list.map((p) => p.profileId).toSet().toList();
    if (ids.isEmpty) return list;
    final profiles = await _supabase
        .from('profiles')
        .select('id, full_name, phone')
        .inFilter('id', ids);
    final byId = {for (final p in profiles) p['id'] as String: p};
    return [
      for (final r in rows)
        PaymentRequest.fromJson({
          ...r,
          'profile': byId[r['profile_id']],
        }),
    ];
  }

  Future<void> approve(int id, {String? note}) => _supabase.rpc(
        'approve_payment_request',
        params: {'p_request_id': id, 'p_note': note},
      );

  Future<void> reject(int id, {String? note}) => _supabase.rpc(
        'reject_payment_request',
        params: {'p_request_id': id, 'p_note': note},
      );
}

final paymentRepositoryProvider = Provider<PaymentRepository>(
  (ref) => PaymentRepository(ref.read(supabaseProvider)),
);

final myPaymentsProvider = FutureProvider.autoDispose<List<PaymentRequest>>(
  (ref) => ref.read(paymentRepositoryProvider).mine(),
);

final adminPaymentsProvider =
    FutureProvider.autoDispose.family<List<PaymentRequest>, String>(
  (ref, status) => ref.read(paymentRepositoryProvider).forAdmin(status),
);
