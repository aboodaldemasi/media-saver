import 'package:dio/dio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/video_info_model.dart';
import 'hls_parser_service.dart';

class ExtractorService {
  final YoutubeExplode _yt = YoutubeExplode();
  final HlsParserService _hlsParser = HlsParserService();
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  Future<VideoInfoModel> fetchMediaDetails(String url, {String? customTitle, Map<String, String>? headers}) async {
    if (url.contains('youtube.com') || url.contains('youtu.be')) {
      return _extractYouTube(url, customTitle: customTitle);
    }

    // Check for HLS playlist
    if (url.toLowerCase().contains('.m3u8')) {
      return _extractHls(url, customTitle: customTitle, headers: headers);
    }

    // Direct media links (mp4, mkv, webm, etc.)
    return _extractDirectMedia(url, customTitle: customTitle, headers: headers);
  }

  Future<VideoInfoModel> _extractYouTube(String url, {String? customTitle}) async {
    final video = await _yt.videos.get(url);
    final manifest = await _getManifestWithRetry(video.id);

    final bestAudio = manifest.audioOnly.isNotEmpty
        ? manifest.audioOnly.withHighestBitrate()
        : null;

    final List<VideoQualityOption> options = [];

    // 1. Video-only streams (1080p, 720p, 4K ...) merged with the best audio.
    final seenLabels = <String>{};
    final sortedVideoOnly = manifest.videoOnly.toList()
      ..sort((a, b) {
        final byHeight =
            b.videoResolution.height.compareTo(a.videoResolution.height);
        if (byHeight != 0) return byHeight;
        // Prefer MP4/H.264 because it muxes faster and plays everywhere.
        final aMp4 = a.codec.toString().toLowerCase().contains('avc1') ||
            a.container.name.toLowerCase().contains('mp4');
        final bMp4 = b.codec.toString().toLowerCase().contains('avc1') ||
            b.container.name.toLowerCase().contains('mp4');
        if (aMp4 != bMp4) return aMp4 ? -1 : 1;
        return b.bitrate.compareTo(a.bitrate);
      });

    for (var stream in sortedVideoOnly) {
      final label = stream.qualityLabel; // e.g., 2160p60 or 1080p
      if (seenLabels.contains(label)) continue;
      seenLabels.add(label);

      final totalSizeMB =
          stream.size.totalMegaBytes + (bestAudio?.size.totalMegaBytes ?? 0);

      options.add(VideoQualityOption(
        qualityLabel: label,
        format: 'MP4',
        fileSize: '${totalSizeMB.toStringAsFixed(1)} MB',
        streamUrl: stream.url.toString(),
        audioUrl: bestAudio?.url.toString(),
        requiresMuxing: true,
        streamBytes: stream.size.totalBytes,
        audioBytes: bestAudio?.size.totalBytes ?? 0,
      ));
    }

    // 2. Muxed streams ready to go (usually 360p).
    for (var stream in manifest.muxed) {
      if (seenLabels.contains(stream.qualityLabel)) continue;
      seenLabels.add(stream.qualityLabel);
      options.add(VideoQualityOption(
        qualityLabel: stream.qualityLabel,
        format: stream.container.name.toUpperCase(),
        fileSize: '${stream.size.totalMegaBytes.toStringAsFixed(1)} MB',
        streamUrl: stream.url.toString(),
        requiresMuxing: false,
        streamBytes: stream.size.totalBytes,
      ));
    }

    // 3. Audio only option (highest quality).
    if (bestAudio != null) {
      options.add(VideoQualityOption(
        qualityLabel: 'Audio Only (HQ)',
        format: 'M4A',
        fileSize: '${bestAudio.size.totalMegaBytes.toStringAsFixed(1)} MB',
        streamUrl: bestAudio.url.toString(),
        isAudioOnly: true,
        streamBytes: bestAudio.size.totalBytes,
      ));
    }

    return VideoInfoModel(
      id: video.id.value,
      title: customTitle ?? video.title,
      author: video.author,
      thumbnailUrl: video.thumbnails.highResUrl,
      duration: video.duration ?? Duration.zero,
      qualities: options,
      sourceUrl: 'https://www.youtube.com/watch?v=${video.id.value}',
    );
  }

  /// YouTube keeps invalidating freshly generated URLs. Retrying creates a new
  /// player response with fresh signatures instead of failing the whole task.
  Future<StreamManifest> _getManifestWithRetry(VideoId videoId) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        return await _yt.videos.streamsClient.getManifest(videoId);
      } catch (e) {
        lastError = e;
        if (attempt < 2) {
          await Future.delayed(Duration(milliseconds: 450 * (attempt + 1)));
        }
      }
    }
    throw _youtubeFriendlyError(lastError);
  }

  Exception _youtubeFriendlyError(Object? error) {
    final raw = error?.toString() ?? '';
    if (raw.contains('403')) {
      return Exception(
        'رفض يوتيوب تجهيز الرابط (403). أعد المحاولة بعد لحظات.',
      );
    }
    if (raw.toLowerCase().contains('sign in') ||
        raw.toLowerCase().contains('not a bot')) {
      return Exception(
        'يوتيوب يطلب تسجيل الدخول لهذا الفيديو. جرّب فيديو آخر.',
      );
    }
    return Exception(
      'تعذر جلب روابط الفيديو من يوتيوب. أعد المحاولة بعد لحظات.',
    );
  }

  Future<VideoInfoModel> _extractHls(String url, {String? customTitle, Map<String, String>? headers}) async {
    final variants = await _hlsParser.parseMasterPlaylist(url, headers: headers);

    final List<VideoQualityOption> options = [];

    // Add each HLS variant as a quality option
    for (final variant in variants) {
      // Fetch size for this variant (lightweight HEAD request)
      final size = await _hlsParser.fetchContentLength(variant.url, variant.headers);
      final sizeStr = size > 0 ? '${(size / 1024 / 1024).toStringAsFixed(1)} MB' : 'Multi-chunk';

      options.add(VideoQualityOption(
        qualityLabel: variant.displayLabel,
        format: 'HLS',
        fileSize: sizeStr,
        streamUrl: variant.url,
        isHls: true,
        headers: variant.headers,
        requiresMuxing: false, // HLS will be handled by FFmpeg directly
      ));
    }

    // Also add the master playlist as a fallback "Auto" option
    options.insert(0, VideoQualityOption(
      qualityLabel: 'Auto (Best Available)',
      format: 'HLS',
      fileSize: 'Adaptive',
      streamUrl: url,
      isHls: true,
      headers: headers,
      requiresMuxing: false,
    ));

    return VideoInfoModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: customTitle ?? _extractTitleFromUrl(url),
      author: Uri.parse(url).host,
      thumbnailUrl: '',
      duration: Duration.zero,
      qualities: options,
      sourceUrl: url,
    );
  }

  Future<VideoInfoModel> _extractDirectMedia(String url, {String? customTitle, Map<String, String>? headers}) async {
    final uri = Uri.parse(url);
    final guessedName = customTitle ??
        (uri.pathSegments.isNotEmpty && uri.pathSegments.last.contains('.')
            ? uri.pathSegments.last
            : 'Direct_Video_${DateTime.now().millisecond}');

    // Fetch file size via HEAD request
    String sizeStr = 'Unknown';
    try {
      final response = await _dio.head(url, options: Options(headers: headers ?? {}));
      final length = response.headers.value('content-length');
      if (length != null) {
        final bytes = int.parse(length);
        sizeStr = '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
      }
    } catch (_) {}

    return VideoInfoModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: guessedName,
      author: uri.host,
      thumbnailUrl: '',
      duration: Duration.zero,
      qualities: [
        VideoQualityOption(
          qualityLabel: 'Original Quality',
          format: _guessFormat(url),
          fileSize: sizeStr,
          streamUrl: url,
          headers: headers,
          isHls: url.toLowerCase().contains('.m3u8') ||
              url.toLowerCase().contains('.mpd'),
        ),
      ],
      sourceUrl: url,
    );
  }

  String _guessFormat(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('.m3u8')) return 'HLS';
    if (lower.contains('.mpd')) return 'DASH';
    if (lower.contains('.mkv')) return 'MKV';
    if (lower.contains('.webm')) return 'WEBM';
    return 'MP4';
  }

  String _extractTitleFromUrl(String url) {
    final uri = Uri.parse(url);
    final segments = uri.pathSegments;
    if (segments.isNotEmpty && segments.last.contains('.')) {
      return segments.last;
    }
    return 'HLS_Stream_${DateTime.now().millisecond}';
  }

  void dispose() => _yt.close();
}