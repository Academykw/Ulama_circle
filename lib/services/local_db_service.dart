import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';

import '../core/constants/app_constants.dart';
import '../hive_registrar.g.dart';
import '../models/app_notification.dart';
import '../models/downloaded_lecture_model.dart';
import '../models/history_entry.dart';

/// The single owner of all Hive access. Nothing else in the app should call
/// `Hive.box(...)` directly — go through this service so box names, adapter
/// registration, and (de)serialization live in one place.
///
/// Two boxes:
///   - `downloaded_lectures` (typed) — the on-disk audio catalog
///   - `app_meta` (untyped key/value) — onboarding flag, theme, playback resume
class LocalDbService {
  late final Box<DownloadedLecture> _downloads;
  late final Box _meta;

  /// Call once during app startup, after `Hive.initFlutter()`.
  Future<void> init() async {
    Hive.registerAdapters(); // from hive_registrar.g.dart
    _downloads = await Hive.openBox<DownloadedLecture>(
        AppConstants.downloadedLecturesBox);
    _meta = await Hive.openBox(AppConstants.appMetaBox);
  }

  // ---------------------------------------------------------------------------
  // Downloaded lectures
  // ---------------------------------------------------------------------------

  bool isDownloaded(String lectureId) => _downloads.containsKey(lectureId);

  DownloadedLecture? getDownload(String lectureId) => _downloads.get(lectureId);

  /// Local file path for a downloaded lecture, or null if not downloaded.
  String? localPathFor(String lectureId) =>
      _downloads.get(lectureId)?.localFilePath;

  Future<void> saveDownload(DownloadedLecture record) =>
      _downloads.put(record.id, record);

  /// Removes only the Hive record. Deleting the actual file on disk is the
  /// DownloadService's job — it owns the filesystem.
  Future<void> removeDownloadRecord(String lectureId) =>
      _downloads.delete(lectureId);

  /// All downloads, newest first — for the Download Manager screen.
  List<DownloadedLecture> allDownloads() {
    final list = _downloads.values.toList()
      ..sort((a, b) => b.downloadedAtEpoch.compareTo(a.downloadedAtEpoch));
    return list;
  }

  int get downloadCount => _downloads.length;

  /// Total bytes used by downloaded audio — drives the "X MB used" display.
  int totalDownloadedBytes() =>
      _downloads.values.fold(0, (sum, d) => sum + d.fileSizeBytes);

  /// Reactive handle for the downloads box, so screens rebuild on change.
  ValueListenable<Box<DownloadedLecture>> downloadsListenable() =>
      _downloads.listenable();

  Future<void> clearAllDownloadRecords() => _downloads.clear();

  // ---------------------------------------------------------------------------
  // App meta (untyped key/value)
  // ---------------------------------------------------------------------------

  bool get onboardingSeen =>
      _meta.get(AppConstants.metaKeyOnboardingSeen, defaultValue: false)
          as bool;

  Future<void> setOnboardingSeen(bool value) =>
      _meta.put(AppConstants.metaKeyOnboardingSeen, value);

  /// Whether the one-time "enable background playback" OEM tip was shown.
  bool get backgroundTipShown =>
      _meta.get(AppConstants.metaKeyBgTipShown, defaultValue: false) as bool;

  Future<void> setBackgroundTipShown(bool value) =>
      _meta.put(AppConstants.metaKeyBgTipShown, value);

  /// Theme mode persisted as a string: 'system' | 'light' | 'dark'.
  String get themeMode =>
      _meta.get(AppConstants.metaKeyThemeMode, defaultValue: 'system')
          as String;

  Future<void> setThemeMode(String mode) =>
      _meta.put(AppConstants.metaKeyThemeMode, mode);

  /// App UI language code ('en' | 'ha' | …); '' = follow the device.
  String get localeCode =>
      _meta.get(AppConstants.metaKeyLocale, defaultValue: '') as String;

  Future<void> setLocaleCode(String code) =>
      _meta.put(AppConstants.metaKeyLocale, code);

  /// Chosen content languages (lowercase, subset of supportedLanguages). An
  /// empty list means "all languages".
  List<String> get preferredLanguages =>
      (_meta.get(AppConstants.metaKeyPreferredLanguages) as List?)
          ?.cast<String>() ??
      const [];

  Future<void> setPreferredLanguages(List<String> langs) =>
      _meta.put(AppConstants.metaKeyPreferredLanguages, langs);

  /// Whether the first-launch language-picker step has been completed.
  bool get languagesChosen =>
      _meta.get(AppConstants.metaKeyLanguagesChosen, defaultValue: false)
          as bool;

  Future<void> setLanguagesChosen(bool value) =>
      _meta.put(AppConstants.metaKeyLanguagesChosen, value);

  bool get isGuest =>
      _meta.get(AppConstants.metaKeyIsGuest, defaultValue: false) as bool;

  Future<void> setIsGuest(bool value) =>
      _meta.put(AppConstants.metaKeyIsGuest, value);

  // ---- In-app review gating ----
  // Count how many things the user has played; once they've listened a few
  // times we ask (once) for a Play Store review at a calm moment (app open).

  int get playCountTotal =>
      _meta.get(AppConstants.metaKeyPlayCount, defaultValue: 0) as int;

  Future<void> incrementPlayCount() =>
      _meta.put(AppConstants.metaKeyPlayCount, playCountTotal + 1);

  bool get reviewAsked =>
      _meta.get(AppConstants.metaKeyReviewAsked, defaultValue: false) as bool;

  Future<void> setReviewAsked(bool value) =>
      _meta.put(AppConstants.metaKeyReviewAsked, value);

  // ---- Resume playback (local cache for instant offline resume) ----
  // Stored under a single map key so we don't need a new Hive box/adapter.
  // The authoritative history still lives in Firestore per the schema; this is
  // just a fast local mirror for "continue listening".

  static const String _positionsKey = 'playback_positions';

  int positionFor(String lectureId) {
    final map = _meta.get(_positionsKey) as Map?;
    final value = map?[lectureId];
    return value is int ? value : 0;
  }

  Future<void> setPosition(String lectureId, int seconds) async {
    final raw = _meta.get(_positionsKey) as Map?;
    final map = <String, int>{
      if (raw != null)
        for (final entry in raw.entries)
          entry.key.toString(): (entry.value is int) ? entry.value as int : 0,
    };
    map[lectureId] = seconds;
    await _meta.put(_positionsKey, map);
  }

  Future<void> clearPosition(String lectureId) async {
    final raw = _meta.get(_positionsKey) as Map?;
    if (raw == null) return;
    final map = Map<String, dynamic>.from(raw)..remove(lectureId);
    await _meta.put(_positionsKey, map);
  }

  // ---- Listening history + resume ("continue listening") ----
  // Stored as a most-recent-first list of maps under one key. Capped so it
  // never grows unbounded. Each entry carries its own resume position.

  static const String _historyKey = 'play_history';
  static const int _historyLimit = 50;

  List<HistoryEntry> history() {
    final raw = _meta.get(_historyKey) as List?;
    if (raw == null) return const [];
    return raw
        .map((e) => HistoryEntry.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  HistoryEntry? historyFor(String lectureId) {
    for (final e in history()) {
      if (e.id == lectureId) return e;
    }
    return null;
  }

  Future<void> _writeHistory(List<HistoryEntry> list) =>
      _meta.put(_historyKey, list.map((e) => e.toMap()).toList());

  /// Adds or moves an entry to the front (most recent). Used when playback of a
  /// lecture starts.
  Future<void> upsertHistory(HistoryEntry entry) async {
    final list = history().where((e) => e.id != entry.id).toList();
    list.insert(0, entry);
    if (list.length > _historyLimit) {
      list.removeRange(_historyLimit, list.length);
    }
    await _writeHistory(list);
  }

  /// Updates the resume position (and real duration once known) for a lecture
  /// already in history, moving it to the front. No-op if not present.
  Future<void> updateHistoryProgress(
    String lectureId, {
    required int positionSeconds,
    int? durationSeconds,
  }) async {
    final list = history();
    final idx = list.indexWhere((e) => e.id == lectureId);
    if (idx == -1) return;
    final updated = list[idx].copyWith(
      positionSeconds: positionSeconds,
      durationSeconds: durationSeconds,
      lastPlayedEpoch: DateTime.now().millisecondsSinceEpoch,
    );
    list.removeAt(idx);
    list.insert(0, updated);
    await _writeHistory(list);
  }

  Future<void> removeHistory(String lectureId) async {
    final list = history().where((e) => e.id != lectureId).toList();
    await _writeHistory(list);
  }

  Future<void> clearHistory() => _meta.delete(_historyKey);

  // ---------------------------------------------------------------------------
  // Notifications inbox (bell) — stored as a most-recent-first list of maps.
  // ---------------------------------------------------------------------------

  static const int _notifLimit = 100;

  List<AppNotification> notifications() {
    final raw = _meta.get(AppConstants.metaKeyNotifications) as List?;
    if (raw == null) return const [];
    return raw
        .map(
            (e) => AppNotification.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  int get unreadNotificationCount =>
      notifications().where((n) => !n.read).length;

  Future<void> _writeNotifications(List<AppNotification> list) => _meta.put(
      AppConstants.metaKeyNotifications, list.map((n) => n.toMap()).toList());

  /// Adds a notification to the front, de-duplicating by id.
  Future<void> addNotification(AppNotification n) async {
    final list = notifications().where((e) => e.id != n.id).toList();
    list.insert(0, n);
    if (list.length > _notifLimit) list.removeRange(_notifLimit, list.length);
    await _writeNotifications(list);
  }

  Future<void> markAllNotificationsRead() async {
    final current = notifications();
    if (current.every((notification) => notification.read)) return;
    final list = current.map((n) => n.copyWith(read: true)).toList();
    await _writeNotifications(list);
  }

  Future<void> clearNotifications() =>
      _meta.delete(AppConstants.metaKeyNotifications);

  /// Reactive handle so the bell + inbox rebuild as notifications change —
  /// covers both the locally cached FCM messages and the read marks kept for
  /// server-side announcements.
  ValueListenable<Box> notificationsListenable() => _meta.listenable(keys: [
        AppConstants.metaKeyNotifications,
        AppConstants.metaKeyReadAnnouncements,
        AppConstants.metaKeyDismissedAnnouncements,
        for (final topic in AppConstants.notificationTopics)
          '${AppConstants.metaKeyNotifPrefPrefix}${topic.topic}',
      ]);

  // ---- Read/dismissed state for `announcements` docs ----
  //
  // The docs are shared by every user, so "read" and "cleared" are per-device
  // facts that live here rather than in Firestore.

  Set<String> _idSet(String key) {
    final raw = _meta.get(key) as List?;
    return raw == null ? <String>{} : raw.map((e) => e.toString()).toSet();
  }

  /// Caps the stored id sets so they can't grow without bound; the inbox only
  /// ever shows the most recent [AppConstants.announcementsInboxLimit] anyway.
  Future<void> _putIdSet(String key, Set<String> ids) {
    final list = ids.toList();
    final capped = list.length > _announcementIdLimit
        ? list.sublist(list.length - _announcementIdLimit)
        : list;
    return _meta.put(key, capped);
  }

  static const int _announcementIdLimit = 300;

  Set<String> readAnnouncementIds() =>
      _idSet(AppConstants.metaKeyReadAnnouncements);

  Set<String> dismissedAnnouncementIds() =>
      _idSet(AppConstants.metaKeyDismissedAnnouncements);

  Future<void> markAnnouncementsRead(Iterable<String> ids) async {
    final current = readAnnouncementIds();
    if (ids.every(current.contains)) return; // nothing new — skip the write
    await _putIdSet(
        AppConstants.metaKeyReadAnnouncements, current..addAll(ids));
  }

  /// "Clear" in the inbox hides the announcements the user has seen — the docs
  /// themselves stay put (only an admin can delete those).
  Future<void> dismissAnnouncements(Iterable<String> ids) => _putIdSet(
      AppConstants.metaKeyDismissedAnnouncements,
      dismissedAnnouncementIds()..addAll(ids));

  // ---- Push notification topic preferences (default on) ----

  bool notifPref(String topic) =>
      _meta.get('${AppConstants.metaKeyNotifPrefPrefix}$topic',
          defaultValue: true) as bool;

  Future<void> setNotifPref(String topic, bool value) =>
      _meta.put('${AppConstants.metaKeyNotifPrefPrefix}$topic', value);
}
