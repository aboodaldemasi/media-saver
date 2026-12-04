class VideoQualityOption {
  final String qualityLabel; // مثل: 4K 2160p, 1080p60, 720p, MP3
  final String format;       // mp4, webm, m4a, HLS
  final String fileSize;
  final String streamUrl;
  final String? audioUrl;    // رابط الصوت المنفصل للجودات العالية (1080p / 4K)
  final bool isAudioOnly;
  final bool requiresMuxing; // هل يحتاج دمج صوت وصورة؟
  final bool isHls;          // هو HLS (m3u8)؟
  final Map<String, String>? headers; // كوكيز، ريفيرر، يو-إيجنت
  final int streamBytes;     // الحجم الدقيق للملف/الفيديو بالبايت
  final int audioBytes;      // الحجم الدقيق للصوت المنفصل بالبايت

  VideoQualityOption({
    required this.qualityLabel,
    required this.format,
    required this.fileSize,
    required this.streamUrl,
    this.audioUrl,
    this.isAudioOnly = false,
    this.requiresMuxing = false,
    this.isHls = false,
    this.headers,
    this.streamBytes = 0,
    this.audioBytes = 0,
  });
}

class VideoInfoModel {
  final String id;
  final String title;
  final String author;
  final String thumbnailUrl;
  final Duration duration;
  final List<VideoQualityOption> qualities;

  /// صفحة الفيديو الأصلية (مثل رابط يوتيوب) لإعادة جلب روابط جديدة عند
  /// انتهاء صلاحية الرابط الحالي.
  final String? sourceUrl;

  VideoInfoModel({
    required this.id,
    required this.title,
    required this.author,
    required this.thumbnailUrl,
    required this.duration,
    required this.qualities,
    this.sourceUrl,
  });
}