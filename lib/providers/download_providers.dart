import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/lecture_model.dart';
import '../services/download_service.dart';
import 'local_db_provider.dart';
import 'auth_provider.dart';

enum DownloadStatus { notDownloaded, downloading, downloaded, failed }

/// Per-lecture download state for the UI. [progress] is 0..1, only meaningful
/// while [status] is downloading.
class DownloadInfo {
  final DownloadStatus status;
  final double progress;
  const DownloadInfo(this.status, [this.progress = 0]);

  static const notDownloaded = DownloadInfo(DownloadStatus.notDownloaded);
  static const downloaded = DownloadInfo(DownloadStatus.downloaded, 1);
}

final downloadServiceProvider = Provider<DownloadService>((ref) {
  return DownloadService(ref.watch(localDbServiceProvider));
});

/// Tracks download state for lectures. Seeded from the persisted Hive records
/// on startup (so already-downloaded lectures show as downloaded immediately),
/// then updated live as the user downloads or deletes.
final downloadControllerProvider =
    NotifierProvider<DownloadController, Map<String, DownloadInfo>>(
  DownloadController.new,
);

class DownloadController extends Notifier<Map<String, DownloadInfo>> {
  final _cancelTokens = <String, CancelToken>{};

  /// Lectures waiting their turn in a series download. They already show as
  /// downloading (indeterminate) so the user sees the whole series respond.
  final _queued = <String>{};
  final _premiumDownloads = <String>{};

  /// Parallel transfers for a series download. Two keeps a long series moving
  /// without saturating a weak mobile connection or the user's data.
  static const seriesConcurrency = 2;

  @override
  Map<String, DownloadInfo> build() {
    ref.listen(hasPremiumProvider, (previous, active) {
      if (!active) cancelAll(_premiumDownloads.toList());
    });
    ref.listen(currentUidProvider, (previous, next) {
      if (previous != next) cancelAll({..._queued, ..._cancelTokens.keys});
    });
    ref.onDispose(() {
      final tokens = _cancelTokens.values.toList();
      _cancelTokens.clear();
      _queued.clear();
      _premiumDownloads.clear();
      for (final token in tokens) {
        token.cancel('Download controller disposed');
      }
    });
    final db = ref.read(localDbServiceProvider);
    return {
      for (final rec in db.allDownloads()) rec.id: DownloadInfo.downloaded,
    };
  }

  void _set(String id, DownloadInfo info) {
    state = {...state, id: info};
  }

  DownloadInfo infoFor(String lectureId) =>
      state[lectureId] ?? DownloadInfo.notDownloaded;

  /// Downloads a lecture, streaming progress into [state]. No-op if it's already
  /// downloaded or currently downloading.
  Future<void> download(LectureModel lecture) async {
    if (_busyOrDone(lecture.id)) return;
    final user = ref.read(currentUserDocProvider).asData?.value;
    if (user == null || user.isGuest || user.hasExpiredPremium) return;
    if (user.hasPremium) _premiumDownloads.add(lecture.id);
    await _transfer(lecture);
  }

  bool _busyOrDone(String id) {
    final status = infoFor(id).status;
    return status == DownloadStatus.downloading ||
        status == DownloadStatus.downloaded;
  }

  /// Downloads every lecture in [lectures] that isn't already downloaded or
  /// in progress, [seriesConcurrency] at a time, in the order given.
  ///
  /// The UI gate explains the plans; this guard also protects the queue when
  /// access changes after confirmation or while downloads are running.
  Future<void> downloadAll(List<LectureModel> lectures) async {
    if (!(ref.read(currentUserDocProvider).asData?.value?.hasPremium ?? false)) {
      return;
    }
    final pending = [
      for (final lecture in lectures)
        if (!_busyOrDone(lecture.id)) lecture,
    ];
    if (pending.isEmpty) return;
    _queued.addAll(pending.map((l) => l.id));
    _premiumDownloads.addAll(pending.map((l) => l.id));
    state = {
      ...state,
      for (final l in pending)
        l.id: const DownloadInfo(DownloadStatus.downloading),
    };

    var next = 0;
    Future<void> worker() async {
      while (next < pending.length) {
        if (!ref.mounted) return;
        if (!(ref.read(currentUserDocProvider).asData?.value?.hasPremium ??
            false)) {
          cancelAll(pending.map((lecture) => lecture.id));
          return;
        }
        final lecture = pending[next++];
        // Removed from the queue means it was cancelled while waiting.
        if (!_queued.remove(lecture.id)) continue;
        // Playing a queued lecture can finish caching it first.
        if (infoFor(lecture.id).status == DownloadStatus.downloaded) continue;
        await _transfer(lecture);
      }
    }

    await Future.wait([
      for (var i = 0; i < min(seriesConcurrency, pending.length); i++) worker(),
    ]);
  }

  /// Cancels every queued or in-flight download among [lectureIds].
  void cancelAll(Iterable<String> lectureIds) {
    for (final id in lectureIds) {
      if (infoFor(id).status == DownloadStatus.downloading) cancel(id);
    }
  }

  Future<void> _transfer(LectureModel lecture) async {
    final id = lecture.id;
    final uid = ref.read(currentUidProvider);
    final premiumTransfer = _premiumDownloads.contains(id);
    bool canSave() {
      if (!ref.mounted) return false;
      final user = ref.read(currentUserDocProvider).asData?.value;
      return ref.read(currentUidProvider) == uid &&
          user != null &&
          !user.hasExpiredPremium &&
          (!premiumTransfer || user.hasPremium);
    }

    final token = CancelToken();
    _cancelTokens[id] = token;
    _set(id, const DownloadInfo(DownloadStatus.downloading, 0));

    try {
      await ref.read(downloadServiceProvider).download(
        lecture,
        cancelToken: token,
        canSave: canSave,
        onProgress: (received, total) {
          if (!identical(_cancelTokens[id], token)) return;
          if (!canSave()) {
            if (identical(_cancelTokens[id], token)) cancel(id);
            return;
          }
          if (identical(_cancelTokens[id], token) && total > 0) {
            _set(
                id, DownloadInfo(DownloadStatus.downloading, received / total));
          }
        },
      );
      if (identical(_cancelTokens[id], token)) {
        _set(id, DownloadInfo.downloaded);
      }
    } on DioException catch (e) {
      if (!identical(_cancelTokens[id], token)) return;
      // A user cancel resets to not-downloaded; anything else is a failure.
      _set(
          id,
          CancelToken.isCancel(e)
              ? DownloadInfo.notDownloaded
              : const DownloadInfo(DownloadStatus.failed));
    } catch (_) {
      if (identical(_cancelTokens[id], token)) {
        _set(id, const DownloadInfo(DownloadStatus.failed));
      }
    } finally {
      if (identical(_cancelTokens[id], token)) {
        _cancelTokens.remove(id);
        _premiumDownloads.remove(id);
      }
    }
  }

  /// Reflects background caching progress from the player's LockCachingAudioSource
  /// into the shared download state — so tapping *play* also lights up the tile's
  /// download indicator. Ignored once the lecture is already downloaded.
  void reportCacheProgress(String lectureId, double progress) {
    if (infoFor(lectureId).status == DownloadStatus.downloaded) return;
    if (progress >= 1.0) return; // completion handled by markCached
    _set(lectureId, DownloadInfo(DownloadStatus.downloading, progress));
  }

  /// Called when the player finished caching a lecture during playback. Persists
  /// the record and flips state to downloaded.
  Future<void> markCached(LectureModel lecture, File file) async {
    if (infoFor(lecture.id).status == DownloadStatus.downloaded) return;
    await ref.read(downloadServiceProvider).registerExistingFile(lecture, file);
    _set(lecture.id, DownloadInfo.downloaded);
  }

  /// Cancels an in-flight download.
  void cancel(String lectureId) {
    _premiumDownloads.remove(lectureId);
    _queued.remove(lectureId);
    _cancelTokens[lectureId]?.cancel('cancelled by user');
    _cancelTokens.remove(lectureId);
    _set(lectureId, DownloadInfo.notDownloaded);
  }

  /// Deletes a downloaded lecture (file + record) and resets its state.
  Future<void> delete(String lectureId) async {
    await ref.read(downloadServiceProvider).delete(lectureId);
    final next = {...state}..remove(lectureId);
    state = next;
  }
}

/// Reactive per-lecture download info for widgets. Watch this to rebuild a tile
/// as its download progresses.
final downloadInfoProvider =
    Provider.family<DownloadInfo, String>((ref, lectureId) {
  final map = ref.watch(downloadControllerProvider);
  return map[lectureId] ?? DownloadInfo.notDownloaded;
});
