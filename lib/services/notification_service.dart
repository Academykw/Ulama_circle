import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../core/constants/app_constants.dart';
import '../models/app_notification.dart';
import 'local_db_service.dart';

/// Must be a top-level function. For notification-payload messages the OS shows
/// the system tray notification automatically while the app is backgrounded or
/// terminated, so there's nothing to do here yet — kept as the required hook.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Intentionally minimal — see the doc comment above.
}

/// Wraps Firebase Cloud Messaging: permission, topic subscriptions, and routing
/// incoming messages into the local notifications inbox ([LocalDbService]).
class NotificationService {
  NotificationService(this._db);

  static final _supportOpens = StreamController<String>.broadcast();
  static Stream<String> get supportOpens => _supportOpens.stream;
  static String? _pendingSupportUid;
  static String? takePendingSupportUid() {
    final uid = _pendingSupportUid;
    _pendingSupportUid = null;
    return uid;
  }

  static void _supportTapped(RemoteMessage message) {
    final uid = message.data['uid'];
    if (message.data['type'] != 'support' ||
        uid == null ||
        FirebaseAuth.instance.currentUser?.uid != uid) {
      return;
    }
    _pendingSupportUid = uid;
    _supportOpens.add(uid);
  }

  final LocalDbService _db;
  final _fcm = FirebaseMessaging.instance;
  bool _initialized = false;
  Future<void> _topicSync = Future.value();

  /// Call once at startup (after Firebase + Hive are ready).
  Future<void> init() async {
    if (_initialized) return;
    await _fcm.requestPermission();
    await _fcm.setForegroundNotificationPresentationOptions(
        alert: true, badge: true, sound: true);
    _initialized = true;

    // Foreground messages: the OS won't show a tray notification, so we record
    // it in the inbox ourselves.
    FirebaseMessaging.onMessage.listen((message) async {
      if (message.data['uid'] != null &&
          message.data['uid'] != FirebaseAuth.instance.currentUser?.uid) {
        return;
      }
      final topic = message.data['topic'];
      for (final language in AppConstants.supportedLanguages) {
        if (topic == AppConstants.lectureLanguageTopic(language) &&
            (!_db.notifPref(AppConstants.topicNewLectures) ||
                (_db.preferredLanguages.isNotEmpty &&
                    !_db.preferredLanguages.contains(language)))) {
          return;
        }
      }
      await _record(message);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          await const MethodChannel('ulama/app')
              .invokeMethod('showNotification', {
            'id':
                message.messageId ?? message.data['announcementId'] ?? 'ulama',
            'title': message.notification?.title ?? 'Ulama Circle',
            'body': message.notification?.body ?? message.data['body'] ?? '',
          });
        } catch (error) {
          debugPrint('Foreground notification unavailable: $error');
        }
      }
    });
    _fcm.onTokenRefresh.listen((_) => _registerDevice());
    FirebaseAuth.instance.authStateChanges().listen((_) => _registerDevice());
    await _registerDevice();

    // App opened from a background notification tap.
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      unawaited(_record(message));
      _supportTapped(message);
    });

    // App launched from a terminated-state notification tap.
    final initial = await _fcm.getInitialMessage();
    if (initial != null) {
      unawaited(_record(initial));
      _supportTapped(initial);
    }

    // Sync topic subscriptions to the saved preferences.
    for (final t in AppConstants.notificationTopics) {
      await _applyTopic(t.topic, _db.notifPref(t.topic));
    }
    await syncLectureLanguages();
  }

  Future<void> _registerDevice() async {
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final token = await _fcm.getToken();
      if (token != null) {
        await FirebaseFunctions.instance
            .httpsCallable('registerNotificationDevice')
            .call({'token': token});
      }
    } catch (error) {
      debugPrint('Notification device registration failed: $error');
    }
  }

  static Future<void> unregisterCurrentDevice() async {
    if (kIsWeb) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) {
        await FirebaseFunctions.instance
            .httpsCallable('registerNotificationDevice')
            .call({'token': token, 'remove': true}).timeout(
                const Duration(seconds: 5));
      }
    } catch (error) {
      debugPrint('Notification device removal failed: $error');
    } finally {
      try {
        await FirebaseMessaging.instance.deleteToken();
      } catch (error) {
        debugPrint('Notification token cleanup failed: $error');
      }
    }
  }

  Future<void> syncLectureLanguages() =>
      _topicSync = _topicSync.then((_) async {
        final selected = _db.preferredLanguages.toSet();
        final enabled = _db.notifPref(AppConstants.topicNewLectures);
        for (final language in AppConstants.supportedLanguages) {
          await _applyTopic(AppConstants.lectureLanguageTopic(language),
              enabled && (selected.isEmpty || selected.contains(language)));
        }
      });

  Future<void> _record(RemoteMessage message) async {
    // Private messages stay in the owner's server inbox, not a shared-device cache.
    final type = message.data['type'];
    if (type == 'premium' || type == 'premium_expired' || type == 'support') {
      return;
    }
    final n = message.notification;
    final data = message.data;
    final title = n?.title ?? data['title'] ?? 'Ulama Circle';
    final body = n?.body ?? data['body'] ?? '';
    if (title.isEmpty && body.isEmpty) return;
    await _db.addNotification(AppNotification(
      // Admin sends carry the `announcements` doc id — key on it so this local
      // copy and the Firestore one collapse into a single inbox row.
      id: data['announcementId'] ??
          message.messageId ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      title: title,
      body: body,
      receivedAtEpoch: DateTime.now().millisecondsSinceEpoch,
      type: data['type'] ?? 'general',
      topic: data['topic'] ?? '',
    ));
  }

  /// Toggle a topic subscription and persist the preference.
  Future<void> setTopicEnabled(String topic, bool enabled) async {
    await _db.setNotifPref(topic, enabled);
    await _applyTopic(topic, enabled);
    if (topic == AppConstants.topicNewLectures) await syncLectureLanguages();
  }

  Future<void> _applyTopic(String topic, bool enabled) async {
    try {
      if (enabled) {
        await _fcm.subscribeToTopic(topic);
      } else {
        await _fcm.unsubscribeFromTopic(topic);
      }
    } catch (e) {
      // Topic (un)subscription needs network; failures are non-fatal — the saved
      // preference is the source of truth and re-syncs on next launch.
      debugPrint('FCM topic "$topic" toggle failed: $e');
    }
  }
}
