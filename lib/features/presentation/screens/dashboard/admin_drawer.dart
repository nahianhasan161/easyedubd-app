import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/core/providers/auth_notifier.dart';
import 'package:easyedubd_app/features/presentation/screens/profile/profile_provider.dart';
import 'package:easyedubd_app/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminDrawer extends ConsumerWidget {
  const AdminDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(currentProfileProvider);
    final isAdmin = ref.watch(isAdminProvider);
    final config = ref.watch(appConfigProvider).value ?? AppConfig.defaults;
    final email = Supabase.instance.client.auth.currentUser?.email ?? '';
    final profile = profileAsync.value;

    final name = profile?.fullName?.isNotEmpty == true
        ? profile!.fullName!
        : (email.isNotEmpty ? email : 'User');
    final avatarUrl = profile?.avatarUrl;
    final imageProvider = (avatarUrl != null && avatarUrl.isNotEmpty)
        ? NetworkImage(avatarUrl)
        : null;
    final role = (profile?.role ?? 'user').toLowerCase() == 'admin'
        ? 'Admin'
        : 'User';

    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          UserAccountsDrawerHeader(
            accountName: Text(name),
            accountEmail: Row(
              children: [
                Expanded(
                  child: Text(
                    email,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    role,
                    style: const TextStyle(
                      color: Colors.deepPurple,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            currentAccountPicture: CircleAvatar(
              backgroundImage: imageProvider,
              backgroundColor: Colors.white,
              child: imageProvider == null
                  ? Text(
                      name.isNotEmpty ? name[0].toUpperCase() : 'U',
                      style: const TextStyle(
                        color: Colors.deepPurple,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  : null,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.dashboard_outlined),
            title: const Text('Dashboard'),
            onTap: () {
              final router = GoRouter.of(context);
              context.pop();
              router.go('/dashboard');
            },
          ),
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('My Profile'),
            onTap: () {
              final router = GoRouter.of(context);
              context.pop();
              router.push('/profile');
            },
          ),
          if (config.liveEnabled)
            ListTile(
            leading: const Icon(Icons.live_tv_outlined),
            title: const Text('Live Classes'),
            onTap: () {
              final router = GoRouter.of(context);
              context.pop();
              router.push('/live');
            },
          ),
          if (config.downloadsEnabled)
            ListTile(
            leading: const Icon(Icons.download_for_offline_outlined),
            title: const Text('Downloads'),
            onTap: () {
              final router = GoRouter.of(context);
              context.pop();
              router.push('/downloads');
            },
          ),
          if (config.paymentsEnabled)
            ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('My Payments'),
            onTap: () {
              final router = GoRouter.of(context);
              context.pop();
              router.push('/payments');
            },
          ),
          ListTile(
            leading: const Icon(Icons.headset_mic_rounded),
            title: const Text('Contact'),
            onTap: () {
              context.pop();
              context.push('/contact');
            },
          ),
          if (isAdmin) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                'ADMIN',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey[600],
                  letterSpacing: 1,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.manage_accounts_outlined),
              title: const Text('User Management'),
              onTap: () {
                final router = GoRouter.of(context);
                context.pop();
                router.push('/admin/users');
              },
            ),
            ListTile(
              leading: const Icon(Icons.school_outlined),
              title: const Text('Course Management'),
              onTap: () {
                final router = GoRouter.of(context);
                context.pop();
                router.push('/admin/course-management');
              },
            ),
            ListTile(
              leading: const Icon(Icons.collections_bookmark_outlined),
              title: const Text('Bundles'),
              onTap: () {
                final router = GoRouter.of(context);
                context.pop();
                router.push('/admin/bundles');
              },
            ),
            ListTile(
              leading: const Icon(Icons.local_offer_outlined),
              title: const Text('Promotions'),
              onTap: () {
                final router = GoRouter.of(context);
                context.pop();
                router.push('/admin/promotions');
              },
            ),
            ListTile(
              leading: const Icon(Icons.lock_open_outlined),
              title: const Text('Free YouTube Lessons'),
              onTap: () {
                final router = GoRouter.of(context);
                context.pop();
                router.push('/admin/public-lessons');
              },
            ),
            if (config.platformReady)
            ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: const Text('Payment Requests'),
              onTap: () {
                final router = GoRouter.of(context);
                context.pop();
                router.push('/admin/payments');
              },
            ),
            if (config.platformReady)
            ListTile(
              leading: const Icon(Icons.podcasts_outlined),
              title: const Text('Live Class Management'),
              onTap: () {
                final router = GoRouter.of(context);
                context.pop();
                router.push('/admin/live-classes');
              },
            ),
          ],
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Logout'),
            onTap: () async {
              final confirmed = await showConfirmDialog(
                context,
                title: 'Logout',
                content: 'Are you sure you want to log out?',
                confirmLabel: 'Logout',
                isDestructive: true,
              );
              if (confirmed && context.mounted) {
                context.pop();
                ref.read(authControllerProvider.notifier).logout();
              }
            },
          ),
        ],
      ),
    );
  }
}
