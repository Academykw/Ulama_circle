import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/app_notification.dart';
import '../../providers/auth_provider.dart';
import '../models/billing_record.dart';
import '../services/admin_service.dart';

/// Single AdminService instance for the panel.
final adminServiceProvider = Provider<AdminService>((ref) => AdminService());

/// The sections in the admin sidebar.
enum AdminSection {
  dashboard,
  sheikhs,
  lectures,
  reciters,
  recitations,
  categories,
  notifications,
  users,
  support,
  billing,
  account,
}

final adminAccountProvider = StreamProvider.autoDispose<User?>((ref) {
  return ref.watch(authServiceProvider).userChanges();
});

/// Which section is showing in the shell.
final adminSectionProvider =
    NotifierProvider<AdminSectionNotifier, AdminSection>(
  AdminSectionNotifier.new,
);

class AdminSectionNotifier extends Notifier<AdminSection> {
  @override
  AdminSection build() => AdminSection.dashboard;
  void select(AdminSection s) => state = s;
}

/// Messages already sent to the in-app inbox — the "Sent" list in the
/// Notifications module.
final sentAnnouncementsProvider = StreamProvider<List<AppNotification>>((ref) {
  return ref.watch(adminServiceProvider).watchAnnouncements();
});

final billingDashboardProvider = FutureProvider<BillingDashboardData>((ref) {
  return ref.watch(adminServiceProvider).fetchBillingDashboard();
});
