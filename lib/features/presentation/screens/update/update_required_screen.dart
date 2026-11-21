import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shown when this build is below `app_config.min_supported_build`.
class UpdateRequiredScreen extends ConsumerWidget {
  const UpdateRequiredScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider).value ?? AppConfig.defaults;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.system_update, size: 72, color: Colors.deepPurple),
                const SizedBox(height: 20),
                const Text(
                  'Update required',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                const Text(
                  'A new version of Easy Education BD is available. Please '
                  'update to keep watching your courses.\n'
                  'নতুন ভার্সন আপডেট করুন।',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse(config.updateUrl),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.download),
                  label: const Text('Update now'),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(appConfigProvider),
                  child: const Text('I\'ve updated, check again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
