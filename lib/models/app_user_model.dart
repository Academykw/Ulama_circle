import 'package:cloud_firestore/cloud_firestore.dart';

/// Mirrors a `users/{uid}` document. Named `AppUser` to avoid colliding with
/// Firebase Auth's own `User` type.
class AppUser {
  final String uid;
  final String displayName;
  final bool isGuest;
  final List<String> favorites;
  final String avatarEmoji; // user-chosen emoji avatar; '' = default icon
  /// Set only by Cloud Functions (purchase verification / Play RTDN) or by an
  /// admin in the dashboard — the Firestore rules reject client writes to it.
  final bool isPremium;

  /// When the current subscription lapses. Null means no expiry (an admin
  /// grant). A past date means the subscription ran out, so always read
  /// entitlement through [hasPremium] rather than [isPremium] directly.
  final DateTime? premiumExpiresAt;

  /// Play product id ('premium_monthly'...) or 'admin' for a manual grant.
  final String premiumSource;

  const AppUser({
    required this.uid,
    required this.displayName,
    required this.isGuest,
    this.favorites = const [],
    this.avatarEmoji = '',
    this.isPremium = false,
    this.premiumExpiresAt,
    this.premiumSource = '',
  });

  /// The entitlement check the app should use everywhere. Guards against a
  /// stale isPremium left behind by a lapsed subscription (RTDN can be delayed,
  /// and the device may be offline when it arrives).
  bool get hasPremium {
    if (!isPremium) return false;
    final until = premiumExpiresAt;
    return until == null || until.isAfter(DateTime.now());
  }

  /// True when a paid subscription or timed admin grant has run out.
  /// Excludes the one-time welcome trial so new listeners return smoothly to
  /// their daily free download allowance once the trial ends.
  bool get hasExpiredPremium =>
      premiumSource != 'trial' &&
      premiumExpiresAt != null &&
      !premiumExpiresAt!.isAfter(DateTime.now());

  factory AppUser.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return AppUser(
      uid: doc.id,
      displayName: data['displayName'] as String? ?? '',
      isGuest: data['isGuest'] as bool? ?? false,
      favorites: List<String>.from(data['favorites'] as List? ?? const []),
      avatarEmoji: data['avatarEmoji'] as String? ?? '',
      isPremium: data['isPremium'] as bool? ?? false,
      premiumExpiresAt: (data['premiumExpiresAt'] as Timestamp?)?.toDate(),
      premiumSource: data['premiumSource'] as String? ?? '',
    );
  }

  /// Written on first sign-in. `history` lives here too per the schema but is
  /// updated by the player later, so it starts empty.
  Map<String, dynamic> toFirestore() => {
        'displayName': displayName,
        'isGuest': isGuest,
        'favorites': favorites,
        'avatarEmoji': avatarEmoji,
        'history': const [],
      };
}
