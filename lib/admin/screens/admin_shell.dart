import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../../providers/support_providers.dart';
import '../admin_theme.dart';
import '../providers/admin_providers.dart';
import 'account/admin_account_screen.dart';
import 'categories/categories_admin_screen.dart';
import 'billing/billing_admin_screen.dart';
import 'dashboard/dashboard_screen.dart';
import 'lectures/lectures_admin_screen.dart';
import 'notifications/notifications_admin_screen.dart';
import 'recitations/recitations_admin_screen.dart';
import 'reciters/reciters_admin_screen.dart';
import 'sheikhs/sheikhs_admin_screen.dart';
import 'users/users_admin_screen.dart';
import 'support/support_admin_screen.dart';

/// The signed-in admin layout: a fixed sidebar + the active section's screen.
class AdminShell extends ConsumerWidget {
  const AdminShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(adminSectionProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Desktop: fixed sidebar beside the content. Tablet/phone: a hamburger
        // AppBar + slide-out drawer, content full width.
        final wide = constraints.maxWidth >= 900;
        if (wide) {
          return Scaffold(
            backgroundColor: AdminTheme.bg,
            body: Row(
              children: [
                const _Sidebar(),
                Expanded(child: _sectionBody(section)),
              ],
            ),
          );
        }
        return Scaffold(
          backgroundColor: AdminTheme.bg,
          appBar: AppBar(
            backgroundColor: AdminTheme.sidebar,
            foregroundColor: Colors.white,
            elevation: 0,
            titleTextStyle: AdminTheme.brand(size: 17),
            title: Text(sectionTitle(section)),
          ),
          drawer: const Drawer(
            width: 288,
            backgroundColor: AdminTheme.sidebar,
            child: _Sidebar(inDrawer: true),
          ),
          body: _sectionBody(section),
        );
      },
    );
  }

  static String sectionTitle(AdminSection section) => switch (section) {
        AdminSection.dashboard => 'Dashboard',
        AdminSection.sheikhs => 'Scholars',
        AdminSection.lectures => 'Lectures',
        AdminSection.reciters => 'Reciters',
        AdminSection.recitations => 'Recitations',
        AdminSection.categories => 'Categories',
        AdminSection.notifications => 'Notifications',
        AdminSection.users => 'Users',
        AdminSection.support => 'Support',
        AdminSection.billing => 'Billing',
        AdminSection.account => 'Account settings',
      };

  Widget _sectionBody(AdminSection section) {
    switch (section) {
      case AdminSection.sheikhs:
        return const SheikhsAdminScreen();
      case AdminSection.dashboard:
        return const DashboardScreen();
      case AdminSection.lectures:
        return const LecturesAdminScreen();
      case AdminSection.reciters:
        return const RecitersAdminScreen();
      case AdminSection.recitations:
        return const RecitationsAdminScreen();
      case AdminSection.categories:
        return const CategoriesAdminScreen();
      case AdminSection.notifications:
        return const NotificationsAdminScreen();
      case AdminSection.users:
        return const UsersAdminScreen();
      case AdminSection.support:
        return const SupportAdminScreen();
      case AdminSection.billing:
        return const BillingAdminScreen();
      case AdminSection.account:
        return const AdminAccountScreen();
    }
  }
}

/// One nav entry.
typedef _Item = ({AdminSection section, String label, IconData icon});

/// A labelled group of nav entries. Grouping beats a flat list of seven —
/// it tells an admin where to look rather than making them read every row.
typedef _Group = ({String label, List<_Item> items});

class _Sidebar extends ConsumerWidget {
  const _Sidebar({this.inDrawer = false});

  /// When shown inside the mobile Drawer, tapping a section also closes it.
  final bool inDrawer;

  static const _groups = <_Group>[
    (
      label: 'OVERVIEW',
      items: [
        (
          section: AdminSection.dashboard,
          label: 'Dashboard',
          icon: Icons.insights_outlined
        ),
      ],
    ),
    (
      label: 'CONTENT',
      items: [
        (
          section: AdminSection.sheikhs,
          label: 'Scholars',
          icon: Icons.groups_outlined
        ),
        (
          section: AdminSection.lectures,
          label: 'Lectures',
          icon: Icons.headset_outlined
        ),
        (
          section: AdminSection.reciters,
          label: 'Reciters',
          icon: Icons.menu_book_outlined
        ),
        (
          section: AdminSection.recitations,
          label: 'Recitations',
          icon: Icons.graphic_eq
        ),
        (
          section: AdminSection.categories,
          label: 'Categories',
          icon: Icons.category_outlined
        ),
      ],
    ),
    (
      label: 'AUDIENCE',
      items: [
        (
          section: AdminSection.users,
          label: 'Users',
          icon: Icons.manage_accounts_outlined
        ),
        (
          section: AdminSection.support,
          label: 'Support',
          icon: Icons.support_agent_outlined
        ),
      ],
    ),
    (
      label: 'OPERATIONS',
      items: [
        (
          section: AdminSection.billing,
          label: 'Billing',
          icon: Icons.payments_outlined
        ),
        (
          section: AdminSection.notifications,
          label: 'Notifications',
          icon: Icons.campaign_outlined
        ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(adminSectionProvider);
    final unreadSupportCount = ref
            .watch(supportThreadsProvider(80))
            .asData
            ?.value
            .where((t) => t.adminUnread > 0)
            .length ??
        0;
    final email = ref.watch(adminAccountProvider).asData?.value?.email ??
        ref.watch(authStateProvider).asData?.value?.email ??
        'Admin';

    return Container(
      width: inDrawer ? double.infinity : 268,
      decoration: const BoxDecoration(
        color: AdminTheme.sidebar,
        // A hairline separator instead of a shadow — crisper against the
        // light content area.
        border: Border(right: BorderSide(color: Color(0xFF2A2B26))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Brand(),
          const SizedBox(height: AdminTheme.space6),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final group in _groups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AdminTheme.space6, 0,
                        AdminTheme.space6, AdminTheme.space2),
                    child: Text(
                      group.label,
                      style: AdminTheme.theme.textTheme.labelSmall
                          ?.copyWith(color: Colors.white38),
                    ),
                  ),
                  for (final item in group.items)
                    _NavItem(
                      label: item.label,
                      icon: item.icon,
                      selected: item.section == active,
                      badgeCount: item.section == AdminSection.support
                          ? unreadSupportCount
                          : 0,
                      onTap: () {
                        ref
                            .read(adminSectionProvider.notifier)
                            .select(item.section);
                        if (inDrawer) Navigator.of(context).maybePop();
                      },
                    ),
                  const SizedBox(height: AdminTheme.space5),
                ],
              ],
            ),
          ),
          _AccountBlock(email: email, inDrawer: inDrawer),
          const SizedBox(height: AdminTheme.space3),
        ],
      ),
    );
  }
}

/// Wordmark: the app's own calligraphy emblem over the Petrona brand face, so
/// the console reads as the same product as the mobile app.
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AdminTheme.space5, AdminTheme.space6, AdminTheme.space5, 0),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(AdminTheme.radiusMd),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Image.asset(
              'assets/images/ulama_splash_emblem.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),
          const SizedBox(width: AdminTheme.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Ulama Circle', style: AdminTheme.brand(size: 17)),
                Text(
                  'Admin console',
                  style: AdminTheme.theme.textTheme.bodySmall
                      ?.copyWith(color: Colors.white38, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AdminTheme.space3, vertical: 1),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              color: selected
                  ? AdminTheme.gold.withValues(alpha: 0.14)
                  : _hovered
                      ? AdminTheme.sidebarHover
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(AdminTheme.radiusSm),
            ),
            padding: const EdgeInsets.symmetric(vertical: AdminTheme.space3),
            child: Row(
              children: [
                // Gold rail on the active row — a clearer "you are here" than
                // a tint alone, which is easy to miss on a dark ground.
                Container(
                  width: 3,
                  height: 18,
                  decoration: BoxDecoration(
                    color: selected ? AdminTheme.gold : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: AdminTheme.space3),
                Icon(
                  widget.icon,
                  size: 19,
                  color: selected
                      ? AdminTheme.gold
                      : (_hovered ? Colors.white : Colors.white60),
                ),
                const SizedBox(width: AdminTheme.space3),
                Expanded(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      color: selected
                          ? Colors.white
                          : (_hovered ? Colors.white : Colors.white70),
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (widget.badgeCount > 0) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AdminTheme.gold,
                      borderRadius: BorderRadius.circular(AdminTheme.radiusPill),
                    ),
                    child: Text(
                      widget.badgeCount > 99 ? '99+' : '${widget.badgeCount}',
                      style: AdminTheme.numeric(
                        size: 11,
                        weight: FontWeight.w800,
                        color: AdminTheme.sidebar,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: AdminTheme.space2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountBlock extends ConsumerWidget {
  const _AccountBlock({required this.email, required this.inDrawer});
  final String email;
  final bool inDrawer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initial = email.isNotEmpty ? email[0].toUpperCase() : 'A';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AdminTheme.space3),
      padding: const EdgeInsets.fromLTRB(AdminTheme.space3, AdminTheme.space2,
          AdminTheme.space2, AdminTheme.space2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(AdminTheme.radiusMd),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
                color: AdminTheme.gold, shape: BoxShape.circle),
            child: Text(
              initial,
              // Dark-on-gold: white on this gold fails contrast badly.
              style: AdminTheme.numeric(
                  size: 15, weight: FontWeight.w800, color: AdminTheme.sidebar),
            ),
          ),
          const SizedBox(width: AdminTheme.space2 + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Signed in',
                    style: TextStyle(color: Colors.white38, fontSize: 11)),
                Text(email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Account settings',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.settings_outlined,
                color: Colors.white70, size: 18),
            onPressed: () {
              ref
                  .read(adminSectionProvider.notifier)
                  .select(AdminSection.account);
              if (inDrawer) Navigator.of(context).pop();
            },
          ),
          IconButton(
            tooltip: 'Sign out',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.logout, color: Colors.white54, size: 18),
            onPressed: () => ref.read(authControllerProvider).signOut(),
          ),
        ],
      ),
    );
  }
}
