enum DownloadStatus { queued, downloading, paused, completed, failed }

class DownloadTaskModel {
  final String id;
  final String title;
  final String thumbnailUrl;
  final String qualityLabel;
  final String format;

  /// رابط الوسائط القابل للتحديث: عند انتهاء صلاحية روابط يوتيوب نستبدله
  /// برابط جديد من غير فقدان بقية بيانات المهمة.
  String url;
  String? audioUrl;
  final String fileName;
  final Map<String, String>? headers;
  final bool isHls;
  final bool requiresMuxing;
  final bool isAudioOnly;
  final int totalDurationMs;
  final int createdAt;
  int streamBytes;
  int audioBytes;

  /// الصفحة الأصلية التي جُلبت منها الوسائط (رابط يوتيوب عادة).
  final String? sourceUrl;

  double progress;
  DownloadStatus status;
  double speed;
  String? eta;
  int downloadedBytes;
  int totalBytes;
  String? error;
  String? savedPath;
  String? savedUri;

  DownloadTaskModel({
    required this.id,
    required this.title,
    required this.thumbnailUrl,
    required this.qualityLabel,
    required this.format,
    required this.url,
    required this.fileName,
    this.audioUrl,
    this.headers,
    this.isHls = false,
    this.requiresMuxing = false,
    this.isAudioOnly = false,
    this.totalDurationMs = 0,
    this.sourceUrl,
    this.streamBytes = 0,
    this.audioBytes = 0,
    int? createdAt,
    this.progress = 0.0,
    this.status = DownloadStatus.queued,
    this.speed = 0.0,
    this.eta,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.error,
    this.savedPath,
    this.savedUri,
  }) : createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;

  bool get isActive =>
      status == DownloadStatus.downloading || status == DownloadStatus.queued;
  bool get isFinished =>
      status == DownloadStatus.completed || status == DownloadStatus.failed;

  String get sizeLabel {
    if (totalBytes <= 0) return '-';
    return formatBytes(totalBytes);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'thumbnailUrl': thumbnailUrl,
    'qualityLabel': qualityLabel,
    'format': format,
    'url': url,
    'audioUrl': audioUrl,
    'fileName': fileName,
    'headers': headers,
    'isHls': isHls,
    'requiresMuxing': requiresMuxing,
    'isAudioOnly': isAudioOnly,
    'totalDurationMs': totalDurationMs,
    'sourceUrl': sourceUrl,
    'streamBytes': streamBytes,
    'audioBytes': audioBytes,
    'createdAt': createdAt,
    'progress': progress,
    'status': status.index,
    'speed': speed,
    'eta': eta,
    'downloadedBytes': downloadedBytes,
    'totalBytes': totalBytes,
    'error': error,
    'savedPath': savedPath,
    'savedUri': savedUri,
  };

  factory DownloadTaskModel.fromJson(Map<String, dynamic> json) {
    return DownloadTaskModel(
      id: json['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
      title: json['title'] ?? 'Unknown',
      thumbnailUrl: json['thumbnailUrl'] ?? '',
      qualityLabel: json['qualityLabel'] ?? '',
      format: json['format'] ?? 'MP4',
      url: json['url'] ?? '',
      audioUrl: json['audioUrl'],
      fileName: json['fileName'] ?? json['savePath'] ?? 'download.mp4',
      headers: json['headers'] != null
          ? Map<String, String>.from(json['headers'])
          : null,
      isHls: json['isHls'] ?? false,
      requiresMuxing: json['requiresMuxing'] ?? false,
      isAudioOnly: json['isAudioOnly'] ?? false,
      totalDurationMs: json['totalDurationMs'] ?? 0,
      sourceUrl: json['sourceUrl'],
      streamBytes: json['streamBytes'] ?? 0,
      audioBytes: json['audioBytes'] ?? 0,
      createdAt: json['createdAt'],
      progress: (json['progress'] ?? 0).toDouble(),
      status: DownloadStatus.values[(json['status'] ?? 0).clamp(0, 4)],
      speed: (json['speed'] ?? 0).toDouble(),
      eta: json['eta'],
      downloadedBytes: json['downloadedBytes'] ?? 0,
      totalBytes: json['totalBytes'] ?? 0,
      error: json['error'],
      savedPath: json['savedPath'] ?? json['savePath'],
      savedUri: json['savedUri'],
    );
  }

  static String formatBytes(num bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '${bytes.toStringAsFixed(0)} B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  static String formatSpeed(double bytesPerSecond) {
    if (bytesPerSecond <= 0) return '0 B/s';
    if (bytesPerSecond < 1024) {
      return '${bytesPerSecond.toStringAsFixed(0)} B/s';
    }
    if (bytesPerSecond < 1024 * 1024) {
      return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(bytesPerSecond / 1024 / 1024).toStringAsFixed(2)} MB/s';
  }
}
