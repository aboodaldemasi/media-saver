import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../models/app_settings.dart';
import '../models/download_task_model.dart';
import '../models/video_info_model.dart';
import '../services/bandwidth_limiter.dart';
import '../services/chunk_downloader_service.dart';
import '../services/extractor_service.dart';
import '../services/muxer_service.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';

class DownloadProvider extends ChangeNotifier {
  final ExtractorService _extractor = ExtractorService();
  final MuxerService _muxer = MuxerService();
  final NotificationService _notifications = NotificationService();
  final StorageService _storage = StorageService();
  final BandwidthLimiter _limiter = BandwidthLimiter();

  AppSettings settings = AppSettings();
  bool initialized = false;

  bool isAnalyzing = false;
  String? errorMessage;
  VideoInfoModel? currentVideoInfo;

  final List<DownloadTaskModel> _tasks = [];
  final Map<String, CancelToken> _cancelTokens = {};
  final Map<String, DateTime> _lastNotification = {};
  Timer? _saveTimer;
  bool _pumping = false;
  int _idCounter = 0;

  List<DownloadTaskModel> get tasks => List.unmodifiable(_tasks);

  int get activeCount => _tasks
      .where((t) =>
          t.status == DownloadStatus.downloading ||
          t.status == DownloadStatus.queued)
      .length;

  int get downloadingCount =>
      _tasks.where((t) => t.status == DownloadStatus.downloading).length;

  int get completedCount =>
      _tasks.where((t) => t.status == DownloadStatus.completed).length;

  double get totalSpeed => _tasks
      .where((t) => t.status == DownloadStatus.downloading)
      .fold(0.0, (sum, t) => sum + t.speed);

  DownloadProvider() {
    _initialize();
  }

  Future<void> _initialize() async {
    settings = await _storage.loadSettings();
    _limiter.setLimitKBps(settings.speedLimitKBps);

    if (settings.notificationsEnabled) {
      await _notifications.initialize();
      await _notifications.requestPermission();
    }

    final savedTasks = await _storage.loadTasks();
    for (final task in savedTasks) {
      task.speed = 0;
      task.eta = null;
      if (task.status == DownloadStatus.downloading ||
          task.status == DownloadStatus.queued) {
        task.status = DownloadStatus.queued;
      }
      _tasks.add(task);
    }

    if (!settings.autoResume) {
      for (final task in _tasks) {
        if (task.status == DownloadStatus.queued) {
          task.status = DownloadStatus.paused;
        }
      }
    }

    initialized = true;
    notifyListeners();
    _pump();
  }

  // ------------------------------------------------------------- analysis

  Future<void> analyzeUrl(
    String url, {
    String? customTitle,
    Map<String, String>? headers,
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;

    isAnalyzing = true;
    errorMessage = null;
    currentVideoInfo = null;
    notifyListeners();

    try {
      currentVideoInfo = await _extractor.fetchMediaDetails(
        trimmed,
        customTitle: customTitle,
        headers: headers,
      );
      if (currentVideoInfo!.qualities.isEmpty) {
        errorMessage = 'لم يتم العثور على أي جودة قابلة للتحميل في هذا الرابط.';
        currentVideoInfo = null;
      }
    } catch (e) {
      errorMessage = _friendlyError(e);
    } finally {
      isAnalyzing = false;
      notifyListeners();
    }
  }

  void clearError() {
    if (errorMessage == null) return;
    errorMessage = null;
    notifyListeners();
  }

  // -------------------------------------------------------------- enqueue

  Future<void> enqueueDownload(
    VideoInfoModel info,
    VideoQualityOption option,
  ) async {
    final ext = _extensionFor(option);
    final fileName = MuxerService.buildFileName(
      '${info.title} ${option.qualityLabel}',
      ext,
    );

    final task = DownloadTaskModel(
      id: '${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}',
      title: info.title,
      thumbnailUrl: info.thumbnailUrl,
      qualityLabel: option.qualityLabel,
      format: option.format,
      url: option.streamUrl,
      audioUrl: option.audioUrl,
      fileName: fileName,
      headers: option.headers,
      isHls: option.isHls,
      requiresMuxing: option.requiresMuxing,
      isAudioOnly: option.isAudioOnly,
      totalDurationMs: info.duration.inMilliseconds,
      sourceUrl: info.sourceUrl ?? option.streamUrl,
      streamBytes: option.streamBytes,
      audioBytes: option.audioBytes,
      status: DownloadStatus.queued,
    );

    _tasks.insert(0, task);
    await _storage.saveTasks(_tasks);
    notifyListeners();
    _pump();
  }

  String _extensionFor(VideoQualityOption option) {
    if (option.isAudioOnly) {
      final f = option.format.toLowerCase();
      if (f.contains('mp3')) return 'mp3';
      if (f.contains('opus')) return 'opus';
      if (f.contains('flac')) return 'flac';
      return 'm4a';
    }
    if (option.requiresMuxing || option.isHls) return 'mp4';
    final f = option.format.toLowerCase();
    if (f == 'mkv' || f == 'webm' || f == 'm4v') return f;
    return 'mp4';
  }

  // --------------------------------------------------------------- engine

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (true) {
        if (downloadingCount >= settings.maxConcurrentDownloads) break;
        final next = _tasks
            .where((t) => t.status == DownloadStatus.queued)
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        if (next.isEmpty) break;
        final task = next.first;
        _runTask(task); // intentionally not awaited
      }
    } finally {
      _pumping = false;
    }
  }

  Future<void> _runTask(DownloadTaskModel task) async {
    if (task.status != DownloadStatus.queued) return;

    task.status = DownloadStatus.downloading;
    task.error = null;
    task.speed = 0;
    task.eta = null;
    final token = CancelToken();
    _cancelTokens[task.id] = token;
    notifyListeners();
    _scheduleSave();

    Directory? workDir;
    try {
      workDir = await _storage.taskDir(task.id);
      final extension = task.fileName.split('.').last;
      final mediaPath = '${workDir.path}/media.$extension';

      var refreshAttempts = 0;
      while (true) {
        try {
          await _executeTask(task, workDir, mediaPath, token);
          break;
        } on HttpStatusException catch (e) {
          // YouTube CDN links expire quickly. Instead of failing the task,
          // fetch a fresh manifest and retry with the new signatures.
          final canRefresh = e.statusCode == 403 &&
              refreshAttempts < 2 &&
              !token.isCancelled &&
              task.status != DownloadStatus.paused;
          if (!canRefresh) rethrow;

          refreshAttempts++;
          task.error = null;
          task.progress = 0;
          task.speed = 0;
          task.eta = null;
          task.downloadedBytes = 0;
          task.totalBytes = 0;
          _notifyProgress(task);
          await Future.delayed(Duration(milliseconds: 700 * refreshAttempts));

          final refreshed = await _refreshTaskStreams(task);
          if (!refreshed) rethrow;
          // A 403 means the CDN rejected this URL. Drop any partial bytes and
          // restart on the freshly issued URL with a single bounded range
          // (bytes=0-(total-1)), which YouTube serves reliably. Keep progress
          // reporting honest.
          await _clearPartials(workDir, mediaPath);
          _notifyProgress(task);
        }
      }

      if (task.status == DownloadStatus.paused || token.isCancelled) {
        return;
      }

      final mediaFile = File(mediaPath);
      if (!await mediaFile.exists()) {
        throw Exception('لم يتم إنشاء الملف النهائي. تحقق من المساحة المتاحة.');
      }

      final published = await _storage.publishFile(
        source: mediaFile,
        fileName: task.fileName,
        preferPublicFolder: settings.saveToPublicDownloads,
      );

      task.savedPath = published.displayPath;
      task.savedUri = published.uri;
      task.progress = 1.0;
      task.downloadedBytes =
          task.totalBytes > 0 ? task.totalBytes : task.downloadedBytes;
      task.status = DownloadStatus.completed;
      task.speed = 0;
      task.eta = null;
      task.error = null;

      if (settings.notificationsEnabled) {
        await _notifications.showCompleted(task);
      }

      try {
        await _storage.deleteTaskDir(task.id);
      } catch (_) {}
    } catch (e) {
      if (task.status == DownloadStatus.paused ||
          (e is DioException && CancelToken.isCancel(e))) {
        task.status = DownloadStatus.paused;
        task.speed = 0;
        task.eta = null;
      } else {
        task.status = DownloadStatus.failed;
        task.speed = 0;
        task.eta = null;
        task.error = _friendlyError(e);
        if (settings.notificationsEnabled) {
          await _notifications.showFailed(task, task.error ?? '');
        }
      }
    } finally {
      _cancelTokens.remove(task.id);
      _lastNotification.remove(task.id);
      await _storage.saveTasks(_tasks);
      notifyListeners();
      _pump();
    }
  }

  Future<void> _executeTask(
    DownloadTaskModel task,
    Directory workDir,
    String mediaPath,
    CancelToken token,
  ) async {
    if (task.requiresMuxing && task.audioUrl != null) {
      await _runMuxedTask(task, workDir, mediaPath, token);
    } else if (task.isHls) {
      await _runHlsTask(task, mediaPath, token);
    } else {
      await _runDirectTask(task, mediaPath, token);
    }
  }

  /// Re-fetches the source page and replaces expired stream URLs with fresh
  /// ones while keeping the same quality the user picked.
  Future<bool> _refreshTaskStreams(DownloadTaskModel task) async {
    final source = task.sourceUrl;
    if (source == null || source.isEmpty) return false;
    try {
      final info = await _extractor.fetchMediaDetails(source);
      VideoQualityOption? match;
      for (final option in info.qualities) {
        if (option.qualityLabel == task.qualityLabel &&
            option.isAudioOnly == task.isAudioOnly &&
            option.requiresMuxing == task.requiresMuxing) {
          match = option;
          break;
        }
      }
      match ??= _firstWhereOrNull(
        info.qualities,
        (option) =>
            option.isAudioOnly == task.isAudioOnly &&
            option.requiresMuxing == task.requiresMuxing,
      );
      if (match == null) return false;

      task.url = match.streamUrl;
      task.audioUrl = match.audioUrl;
      task.streamBytes = match.streamBytes;
      task.audioBytes = match.audioBytes;
      return true;
    } catch (_) {
      return false;
    }
  }

  VideoQualityOption? _firstWhereOrNull(
    List<VideoQualityOption> options,
    bool Function(VideoQualityOption) test,
  ) {
    for (final option in options) {
      if (test(option)) return option;
    }
    return null;
  }

  Future<void> _clearPartials(Directory workDir, String mediaPath) async {
    try {
      await ChunkDownloaderService.clean(mediaPath);
      for (final name in [
        'video.tmp',
        'audio.tmp',
        'video.tmp.parts',
        'audio.tmp.parts',
      ]) {
        final file = File('${workDir.path}/$name');
        if (await file.exists()) await file.delete();
        final dir = Directory('${workDir.path}/$name');
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<void> _runDirectTask(
    DownloadTaskModel task,
    String mediaPath,
    CancelToken token,
  ) async {
    final downloader = ChunkDownloaderService(
      limiter: _limiter,
      connections: task.isHls ? 1 : settings.maxConnections,
    );

    await downloader.download(
      url: task.url,
      destPath: mediaPath,
      cancelToken: token,
      headers: task.headers,
      expectedBytes: task.streamBytes,
      onProgress: (t) {
        _applyTelemetry(task, t);
      },
    );
  }

  Future<void> _runHlsTask(
    DownloadTaskModel task,
    String mediaPath,
    CancelToken token,
  ) async {
    // If a previous run already finished the file, skip straight to publishing.
    final existing = File(mediaPath);
    if (!await existing.exists() || await existing.length() == 0) {
      final ok = await _muxer.downloadHls(
        taskId: task.id,
        url: task.url,
        outputPath: mediaPath,
        headers: task.headers,
        totalDuration: Duration(milliseconds: task.totalDurationMs),
        onProgress: (p) {
          task.progress = p.progress.clamp(0.0, 0.99);
          task.speed = 0;
          task.eta = null;
          _notifyProgress(task);
        },
      );
      if (!ok) {
        throw Exception(_muxer.lastError ?? 'فشل تحميل بث HLS.');
      }
    }
  }

  Future<void> _runMuxedTask(
    DownloadTaskModel task,
    Directory workDir,
    String mediaPath,
    CancelToken token,
  ) async {
    final videoPath = '${workDir.path}/video.tmp';
    final audioPath = '${workDir.path}/audio.tmp';

    final mergedFile = File(mediaPath);
    if (await mergedFile.exists() && await mergedFile.length() > 0) return;

    double videoProgress = 0;
    double audioProgress = 0;
    int videoBytes = 0;
    int audioBytes = 0;
    int videoTotal = 0;
    int audioTotal = 0;

    final videoDownloader = ChunkDownloaderService(
      limiter: _limiter,
      connections: settings.maxConnections,
    );
    final audioDownloader = ChunkDownloaderService(
      limiter: _limiter,
      connections: settings.maxConnections.clamp(1, 4),
    );

    void update() {
      task.progress =
          (videoProgress * 0.70 + audioProgress * 0.20).clamp(0.0, 0.90);
      task.downloadedBytes = videoBytes + audioBytes;
      task.totalBytes = videoTotal + audioTotal;
      _notifyProgress(task);
    }

    // Download the video first, then the audio. Asking the YouTube CDN for
    // two streams at the same time is a common cause of 403 responses.
    await videoDownloader.download(
      url: task.url,
      destPath: videoPath,
      cancelToken: token,
      headers: task.headers,
      expectedBytes: task.streamBytes,
      onProgress: (t) {
        videoProgress = t.progress;
        videoBytes = t.downloaded;
        if (t.total > 0) videoTotal = t.total;
        task.speed = t.speed;
        task.eta = t.eta;
        update();
      },
    );

    videoProgress = 1;
    task.speed = 0;
    update();

    await audioDownloader.download(
      url: task.audioUrl!,
      destPath: audioPath,
      cancelToken: token,
      headers: task.headers,
      expectedBytes: task.audioBytes,
      onProgress: (t) {
        audioProgress = t.progress;
        audioBytes = t.downloaded;
        if (t.total > 0) audioTotal = t.total;
        task.speed = t.speed;
        task.eta = t.eta;
        update();
      },
    );

    audioProgress = 1;
    task.progress = 0.90;
    task.speed = 0;
    task.eta = null;
    _notifyProgress(task);

    final ok = await _muxer.mergeVideoAndAudio(
      taskId: task.id,
      videoPath: videoPath,
      audioPath: audioPath,
      outputPath: mediaPath,
      totalDuration: Duration(milliseconds: task.totalDurationMs),
      onProgress: (p) {
        task.progress = (0.90 + p.progress * 0.10).clamp(0.0, 0.99);
        _notifyProgress(task);
      },
    );

    if (!ok) {
      throw Exception(_muxer.lastError ?? 'فشل دمج الصوت مع الصورة.');
    }
  }

  void _applyTelemetry(DownloadTaskModel task, DownloadTelemetry t) {
    task.progress = t.progress.clamp(0.0, 1.0);
    task.speed = t.speed;
    task.eta = t.eta;
    task.downloadedBytes = t.downloaded;
    if (t.total > 0) task.totalBytes = t.total;
    _notifyProgress(task);
  }

  void _notifyProgress(DownloadTaskModel task) {
    if (settings.notificationsEnabled) {
      final last = _lastNotification[task.id];
      final now = DateTime.now();
      if (last == null || now.difference(last).inSeconds >= 1) {
        _lastNotification[task.id] = now;
        _notifications.showProgress(task);
      }
    }
    _scheduleSave();
    notifyListeners();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 1200), () {
      _storage.saveTasks(_tasks);
    });
  }

  // -------------------------------------------------------------- controls

  Future<void> pauseDownload(String taskId) async {
    final task = _find(taskId);
    if (task == null) return;
    _cancelTokens[taskId]?.cancel();
    await _muxer.cancel(taskId);
    task.status = DownloadStatus.paused;
    task.speed = 0;
    task.eta = null;
    await _storage.saveTasks(_tasks);
    notifyListeners();
    _pump();
  }

  Future<void> resumeDownload(String taskId) async {
    final task = _find(taskId);
    if (task == null) return;
    if (task.status == DownloadStatus.completed) return;
    task.status = DownloadStatus.queued;
    task.error = null;
    task.speed = 0;
    await _storage.saveTasks(_tasks);
    notifyListeners();
    _pump();
  }

  Future<void> removeDownload(String taskId, {bool deleteFiles = true}) async {
    _cancelTokens[taskId]?.cancel();
    await _muxer.cancel(taskId);
    final task = _find(taskId);
    if (task != null) {
      _tasks.remove(task);
      if (deleteFiles && task.status != DownloadStatus.completed) {
        await _storage.deleteTaskDir(taskId);
      }
    }
    _cancelTokens.remove(taskId);
    await _notifications.cancel(taskId);
    await _storage.saveTasks(_tasks);
    notifyListeners();
    _pump();
  }

  Future<void> retryDownload(String taskId) async {
    final task = _find(taskId);
    if (task == null) return;
    task.error = null;
    task.progress = 0;
    task.status = DownloadStatus.queued;
    await _storage.saveTasks(_tasks);
    notifyListeners();
    _pump();
  }

  Future<void> clearCompleted() async {
    _tasks.removeWhere((t) => t.status == DownloadStatus.completed);
    await _storage.saveTasks(_tasks);
    notifyListeners();
  }

  Future<void> clearAll() async {
    for (final task in List<DownloadTaskModel>.from(_tasks)) {
      _cancelTokens[task.id]?.cancel();
      await _muxer.cancel(task.id);
      if (task.status != DownloadStatus.completed) {
        await _storage.deleteTaskDir(task.id);
      }
    }
    _tasks.clear();
    _cancelTokens.clear();
    await _storage.saveTasks(_tasks);
    notifyListeners();
  }

  DownloadTaskModel? _find(String id) {
    for (final t in _tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  // --------------------------------------------------------------- settings

  Future<void> updateSettings(AppSettings next) async {
    settings = next;
    _limiter.setLimitKBps(next.speedLimitKBps);
    await _storage.saveSettings(next);
    if (next.notificationsEnabled) {
      await _notifications.initialize();
      await _notifications.requestPermission();
    }
    notifyListeners();
    _pump();
  }

  String _friendlyError(Object error) {
    final message = error.toString();
    if (error is HttpStatusException) {
      switch (error.statusCode) {
        case 401:
          return 'هذا المحتوى يحتاج تسجيل دخول (401).';
        case 403:
          return 'انتهت صلاحية رابط التحميل (403). أعد المحاولة.';
        case 404:
          return 'الملف غير موجود (404).';
        case 429:
          return 'طلبات كثيرة جدًا (429). انتظر قليلًا ثم أعد المحاولة.';
        default:
          return 'فشل الاتصال بالخادم (HTTP ${error.statusCode}).';
      }
    }
    if (error is DioException) {
      if (CancelToken.isCancel(error)) {
        return 'تم إيقاف التحميل.';
      }
      final response = error.response;
      if (response?.statusCode == 403) {
        return 'رفض الخادم الطلب (403). قد يكون الرابط expired أو يحتاج cookies من المتصفح.';
      }
      if (response?.statusCode == 401) {
        return 'هذا المحتوى يحتاج تسجيل دخول (401).';
      }
      if (response?.statusCode == 404) {
        return 'الملف غير موجود (404).';
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout) {
        return 'انتهت مهلة الاتصال. تحقق من الشبكة وأعد المحاولة.';
      }
      if (error.type == DioExceptionType.connectionError) {
        return 'تعذر الاتصال بالخادم. تحقق من الإنترنت.';
      }
    }
    if (error is SocketException) {
      return 'تعذر الاتصال بالشبكة: ${error.message}';
    }
    if (error is HandshakeException) {
      return 'فشل اتصال آمن (TLS) مع الخادم.';
    }
    if (error is FileSystemException) {
      return 'تعذر حفظ الملف: ${error.message}';
    }
    if (message.contains('No space left')) {
      return 'المساحة غير كافية على الجهاز.';
    }
    // Strip noisy prefixes for readability.
    return message
        .replaceFirst('Exception: ', '')
        .replaceFirst('DioException [unknown]: ', '');
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    for (final token in _cancelTokens.values) {
      token.cancel();
    }
    _extractor.dispose();
    super.dispose();
  }
}
