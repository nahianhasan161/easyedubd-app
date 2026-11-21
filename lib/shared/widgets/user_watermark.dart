import 'dart:async';
import 'dart:math';

import 'package:easyedubd_app/features/presentation/screens/profile/profile_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Faint, moving "who is watching" text over a video (phone + email).
///
/// Screen recording is already blocked, but a phone camera pointed at the
/// screen can't be. The watermark makes such a recording traceable to the
/// account, which is what stops people from sharing or reselling access.
/// It jumps to a random spot every [interval] so it can't be cropped out.
class UserWatermark extends ConsumerStatefulWidget {
  const UserWatermark({
    super.key,
    this.interval = const Duration(seconds: 6),
  });

  final Duration interval;

  @override
  ConsumerState<UserWatermark> createState() => _UserWatermarkState();
}

class _UserWatermarkState extends ConsumerState<UserWatermark> {
  final _random = Random();
  Timer? _timer;
  Alignment _alignment = const Alignment(-0.6, -0.6);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) {
      if (!mounted) return;
      setState(() {
        _alignment = Alignment(
          _random.nextDouble() * 1.6 - 0.8,
          _random.nextDouble() * 1.6 - 0.8,
        );
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _label() {
    final profile = ref.watch(currentProfileProvider).value;
    String? email;
    try {
      email = Supabase.instance.client.auth.currentUser?.email;
    } catch (_) {
      email = null;
    }
    final parts = <String>[
      if (profile?.phone?.trim().isNotEmpty == true) profile!.phone!.trim(),
      if (email?.isNotEmpty == true) email!,
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final label = _label();
    if (label.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedAlign(
        alignment: _alignment,
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeInOut,
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.35),
            fontSize: 12,
            fontWeight: FontWeight.w600,
            shadows: [
              Shadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
