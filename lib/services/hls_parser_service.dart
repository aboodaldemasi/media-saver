import 'dart:async';
import 'package:dio/dio.dart';

class HlsVariant {
  final String qualityLabel; // e.g., "1080p", "720p", "480p"
  final String url; // Can be relative or absolute
  final int bandwidth; // in bps
  final int? width;
  final int? height;
  final String? codecs;
  final String? frameRate;
  final Map<String, String>? headers; // captured from browser

  HlsVariant({
    required this.qualityLabel,
    required this.url,
    required this.bandwidth,
    this.width,
    this.height,
    this.codecs,
    this.frameRate,
    this.headers,
  });

  String get displayLabel {
    if (width != null && height != null) {
      final fps = frameRate != null ? ' @$frameRate' : '';
      return '${height}p$fps';
    }
    return qualityLabel;
  }
}

class HlsParserService {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  Future<List<HlsVariant>> parseMasterPlaylist(String playlistUrl, {Map<String, String>? headers}) async {
    try {
      final response = await _dio.get<String>(
        playlistUrl,
        options: Options(headers: headers ?? {}),
      );

      final content = response.data ?? '';
      if (!content.contains('#EXTM3U')) {
        throw Exception('Not a valid HLS playlist');
      }

      return _parseVariants(content, playlistUrl, headers);
    } catch (e) {
      throw Exception('Failed to parse HLS playlist: $e');
    }
  }

  List<HlsVariant> _parseVariants(String content, String baseUrl, Map<String, String>? headers) {
    final lines = content.split('\n');
    final variants = <HlsVariant>[];
    HlsVariant? currentVariant;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();

      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        currentVariant = _parseStreamInf(line, baseUrl, headers);
      } else if (line.isNotEmpty && !line.startsWith('#') && currentVariant != null) {
        // This is the variant URL
        final variantUrl = _resolveUrl(baseUrl, line);
        variants.add(currentVariant.copyWith(url: variantUrl));
        currentVariant = null;
      }
    }

    // Sort by bandwidth descending (highest quality first)
    variants.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    return variants;
  }

  HlsVariant _parseStreamInf(String line, String baseUrl, Map<String, String>? headers) {
    // Parse #EXT-X-STREAM-INF:BANDWIDTH=1280000,RESOLUTION=1280x720,CODECS="avc1.4d401f,mp4a.40.2",FRAME-RATE=30.0
    final attributes = line.substring('#EXT-X-STREAM-INF:'.length);
    final params = <String, String>{};

    // Parse comma-separated key=value pairs, handling quoted values
    final regex = RegExp(r'([A-Z0-9-]+)=("(?:[^"\\]|\\.)*"|[^,]+)');
    for (final match in regex.allMatches(attributes)) {
      final key = match.group(1);
      var value = match.group(2)!;
      if (value.startsWith('"') && value.endsWith('"')) {
        value = value.substring(1, value.length - 1).replaceAll(r'\"', '"');
      }
      params[key!] = value;
    }

    final bandwidth = int.tryParse(params['BANDWIDTH'] ?? '0') ?? 0;
    String qualityLabel = 'Auto';
    int? width;
    int? height;
    String? frameRate;

    if (params.containsKey('RESOLUTION')) {
      final resParts = params['RESOLUTION']!.split('x');
      if (resParts.length == 2) {
        width = int.tryParse(resParts[0]);
        height = int.tryParse(resParts[1]);
        if (height != null) {
          qualityLabel = '${height}p';
        }
      }
    }

    if (params.containsKey('FRAME-RATE')) {
      frameRate = params['FRAME-RATE'];
    }

    return HlsVariant(
      qualityLabel: qualityLabel,
      url: '', // Will be set on next line
      bandwidth: bandwidth,
      width: width,
      height: height,
      codecs: params['CODECS'],
      frameRate: frameRate,
      headers: headers,
    );
  }

  String _resolveUrl(String baseUrl, String relativeUrl) {
    if (relativeUrl.startsWith('http')) return relativeUrl;
    final uri = Uri.parse(baseUrl);
    final basePath = uri.path.substring(0, uri.path.lastIndexOf('/') + 1);
    return '${uri.scheme}://${uri.host}$basePath$relativeUrl';
  }

  Future<int> fetchContentLength(String url, Map<String, String>? headers) async {
    try {
      final response = await _dio.head(url, options: Options(headers: headers ?? {}));
      final length = response.headers.value('content-length');
      return int.tryParse(length ?? '0') ?? 0;
    } catch (_) {
      return 0;
    }
  }
}

// Extension to copy with modifications
extension HlsVariantCopy on HlsVariant {
  HlsVariant copyWith({
    String? qualityLabel,
    String? url,
    int? bandwidth,
    int? width,
    int? height,
    String? codecs,
    String? frameRate,
    Map<String, String>? headers,
  }) {
    return HlsVariant(
      qualityLabel: qualityLabel ?? this.qualityLabel,
      url: url ?? this.url,
      bandwidth: bandwidth ?? this.bandwidth,
      width: width ?? this.width,
      height: height ?? this.height,
      codecs: codecs ?? this.codecs,
      frameRate: frameRate ?? this.frameRate,
      headers: headers ?? this.headers,
    );
  }
}