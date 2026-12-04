import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import 'bandwidth_limiter.dart';

class DownloadTelemetry {
  final double progress;
  final double speed; // bytes per second
  final String eta;
  final int downloaded;
  final int total;

  DownloadTelemetry({
    required this.progress,
    required this.speed,
    required this.eta,
    required this.downloaded,
    required this.total,
  });
}

class _RangeProbe {
  final int total;
  final bool rangeSupported;
  const _RangeProbe(this.total, this.rangeSupported);
}

/// Thrown when a server answers a ranged request with a full 200 response.
class _RangeUnsupported implements Exception {
  const _RangeUnsupported();
}

/// Thrown for auth/expiry/not-found responses that should not be retried with
/// the same URL. The provider uses this to refresh expired YouTube links.
class HttpStatusException implements Exception {
  final int statusCode;
  final String message;

  const HttpStatusException(this.statusCode, [this.message = '']);

  @override
  String toString() => message.isEmpty ? 'HTTP $statusCode' : message;
}

class _ChunkMeta {
  final int total;
  final int connections;

  const _ChunkMeta(this.total, this.connections);

  Map<String, dynamic> toJson() => {
    'total': total,
    'connections': connections,
  };

  static _ChunkMeta? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final total = (json['total'] as num?)?.toInt() ?? 0;
    final connections = (json['connections'] as num?)?.toInt() ?? 0;
    if (total <= 0 || connections <= 0) return null;
    return _ChunkMeta(total, connections);
  }
}

/// Robust multi-connection downloader with real resumable chunks.
///
/// Every chunk keeps its own `.part` file and its offset is derived from the
/// file length, so pausing, a network drop or even a full app restart never
/// corrupts the final file.
class ChunkDownloaderService {
  ChunkDownloaderService({
    required this.limiter,
    int connections = 8,
  }) : _connections = connections.clamp(1, 32);

  final BandwidthLimiter limiter;
  final int _connections;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 45),
      sendTimeout: const Duration(seconds: 30),
      headers: const {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
        'Accept': '*/*',
        'Accept-Encoding': 'identity',
      },
      // We validate status codes ourselves so we can handle 200 vs 206.
      validateStatus: (_) => true,
    ),
  );

  int _downloaded = 0;
  int _total = 0;
  DateTime _lastSample = DateTime.now();
  DateTime _lastReport = DateTime.now();
  double _speed = 0;
  int _lastSampleBytes = 0;
  void Function(DownloadTelemetry)? _onProgress;

  Future<void> download({
    required String url,
    required String destPath,
    required CancelToken cancelToken,
    required Function(DownloadTelemetry telemetry) onProgress,
    Map<String, String>? headers,
    int expectedBytes = 0,
  }) async {
    _onProgress = onProgress;
    _downloaded = 0;
    _total = 0;
    _speed = 0;
    _lastSample = DateTime.now();
    _lastReport = DateTime.now();
    _lastSampleBytes = 0;

    final requestUrl = _cleanUrl(url);
    final safeHeaders = Map<String, String>.from(headers ?? {})
      ..removeWhere((k, _) => k.toLowerCase() == 'range');

    // YouTube's CDN is very picky: open-ended ranges and many small range
    // requests on the same URL end up as 403. It does accept one bounded range
    // covering the whole (remaining) file. The manifest already gives us the
    // exact size, so use it and send exactly one GET per attempt.
    final singleStreamHost = _isSingleStreamHost(requestUrl);
    final connections = singleStreamHost ? 1 : _connections;

    final probe = singleStreamHost
        ? _RangeProbe(expectedBytes, expectedBytes > 0)
        : await _probe(requestUrl, safeHeaders, cancelToken);
    _total = probe.total;

    // Already fully downloaded during a previous run (e.g. the app was closed
    // after merging audio+video but before the file was published).
    final dest = File(destPath);
    final partsDir = Directory('$destPath.parts');
    if (probe.total > 0 &&
        await dest.exists() &&
        await dest.length() == probe.total &&
        !await partsDir.exists()) {
      _downloaded = probe.total;
      _report(force: true);
      return;
    }

    final canChunk = !singleStreamHost &&
        probe.rangeSupported &&
        probe.total >= 1024 * 1024 &&
        connections > 1;

    if (canChunk) {
      await _downloadChunked(
        url: requestUrl,
        destPath: destPath,
        headers: safeHeaders,
        cancelToken: cancelToken,
        total: probe.total,
        connections: connections,
      );
    } else {
      await _downloadSingle(
        url: requestUrl,
        destPath: destPath,
        headers: safeHeaders,
        cancelToken: cancelToken,
        knownTotal: probe.total,
      );
    }

    _downloaded = _total > 0 ? _total : _downloaded;
    _report(force: true);
  }

  bool _isSingleStreamHost(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('/videoplayback')) return true;
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host == 'googlevideo.com' || host.endsWith('.googlevideo.com');
  }

  /// Removes YouTube's `range` query parameter so our own `Range` headers are
  /// the only ones controlling the requested bytes.
  String _cleanUrl(String url) {
    try {
      final uri = Uri.parse(url);
      if (!uri.queryParameters.containsKey('range')) return url;
      final params = Map<String, String>.from(uri.queryParameters)
        ..remove('range');
      return uri.replace(queryParameters: params).toString();
    } catch (_) {
      return url;
    }
  }

  Future<_RangeProbe> _probe(
    String url,
    Map<String, String> headers,
    CancelToken cancelToken,
  ) async {
    // 1) Ask for a single byte first. A 206 response proves that ranged
    // requests really work, which is what our chunk engine depends on.
    try {
      final res = await _dio.get<ResponseBody>(
        url,
        options: Options(
          headers: {...headers, 'Range': 'bytes=0-0'},
          responseType: ResponseType.stream,
        ),
        cancelToken: cancelToken,
      );
      final status = res.statusCode ?? 0;
      final contentRange = res.headers.value('content-range') ?? '';
      final length =
          int.tryParse(res.headers.value(Headers.contentLengthHeader) ?? '') ??
          0;
      await _drain(res.data?.stream);

      if (status == 206 && contentRange.contains('/')) {
        final total = int.tryParse(contentRange.split('/').last.trim()) ?? 0;
        if (total > 0) return _RangeProbe(total, true);
      }
      if (status == 200) {
        // Range was ignored: treat as a normal single stream.
        return _RangeProbe(length, false);
      }
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) rethrow;
    }

    // 2) HEAD as a fallback for servers that reject the ranged GET.
    try {
      final res = await _dio.head<void>(
        url,
        options: Options(headers: headers),
        cancelToken: cancelToken,
      );
      final length =
          int.tryParse(res.headers.value(Headers.contentLengthHeader) ?? '') ??
          0;
      final acceptRanges =
          (res.headers.value('accept-ranges') ?? '').toLowerCase();
      // Only trust HEAD's Accept-Ranges when there is also a size.
      if (length > 0) {
        return _RangeProbe(length, acceptRanges.contains('bytes'));
      }
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) rethrow;
    }

    return const _RangeProbe(0, false);
  }

  /// Stops a probe stream immediately so a 200 response never downloads the
  /// whole file just to read its headers.
  Future<void> _drain(Stream<List<int>>? stream) async {
    if (stream == null) return;
    try {
      final sub = stream.listen((_) {}, onError: (_) {});
      await sub.cancel();
    } catch (_) {}
  }

  // --------------------------------------------------------------- single

  Future<void> _downloadSingle({
    required String url,
    required String destPath,
    required Map<String, String> headers,
    required CancelToken cancelToken,
    required int knownTotal,
  }) async {
    final file = File(destPath);
    var start = await file.exists() ? await file.length() : 0;
    var total = knownTotal;

    if (total > 0 && start >= total) {
      _downloaded = total;
      _total = total;
      _report(force: true);
      return;
    }

    _downloaded = start;
    _total = total;

    var attempts = 0;
    while (true) {
      if (cancelToken.isCancelled) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: url),
          reason: 'Download paused',
        );
      }

      // A bounded range is the only form YouTube's CDN reliably accepts. When
      // the size is unknown, fall back to an open-ended/plain GET.
      final requestHeaders = <String, String>{...headers};
      if (total > 0) {
        requestHeaders['Range'] = 'bytes=$start-${total - 1}';
      } else if (start > 0) {
        requestHeaders['Range'] = 'bytes=$start-';
      }

      late Response<ResponseBody> res;
      try {
        res = await _dio.get<ResponseBody>(
          url,
          options: Options(
            headers: requestHeaders,
            responseType: ResponseType.stream,
          ),
          cancelToken: cancelToken,
        );
      } catch (e) {
        if (e is DioException && CancelToken.isCancel(e)) rethrow;
        attempts++;
        if (attempts >= 3) rethrow;
        await Future.delayed(Duration(milliseconds: 500 * attempts));
        continue;
      }

      final status = res.statusCode ?? 0;
      if (status == 416) {
        // Nothing left to serve: the file already contains every byte.
        await _drain(res.data?.stream);
        if (start > 0) {
          if (total == 0) total = start;
          break;
        }
        throw HttpStatusException(416, _statusMessage(416));
      }
      if (status >= 400) {
        await _drain(res.data?.stream);
        throw HttpStatusException(status, _statusMessage(status));
      }

      // The server ignored our Range header: restart cleanly.
      if (start > 0 && status != 206) {
        start = 0;
        _downloaded = 0;
        if (await file.exists()) await file.delete();
      }

      final contentRange = res.headers.value('content-range') ?? '';
      var rangeTotal = 0;
      if (contentRange.contains('/')) {
        rangeTotal = int.tryParse(contentRange.split('/').last.trim()) ?? 0;
      }
      final responseTotal = int.tryParse(
            res.headers.value(Headers.contentLengthHeader) ?? '',
          ) ??
          0;
      if (total == 0) {
        if (rangeTotal > 0) {
          total = rangeTotal;
        } else if (status == 206) {
          total = start + responseTotal;
        } else {
          total = responseTotal;
        }
      }
      _total = total;
      _downloaded = start;

      final before = start;
      try {
        await _writeStream(
          res.data!.stream,
          destPath: destPath,
          append: start > 0,
          cancelToken: cancelToken,
        );
      } on DioException catch (e) {
        // A dropped connection keeps every byte written so far; the loop
        // re-measures the file and resumes with a fresh bounded range.
        if (CancelToken.isCancel(e)) rethrow;
      }
      start = await file.exists() ? await file.length() : 0;
      _downloaded = start;

      if (total > 0 && start >= total) break;

      if (start == before) {
        // No progress this round. If the size is unknown we cannot tell how
        // much is left, so stop instead of looping forever.
        if (total == 0) break;
        attempts++;
        if (attempts >= 3) {
          throw Exception(
            'توقف التحميل قبل اكتماله ($start/$total). أعد المحاولة.',
          );
        }
        await Future.delayed(Duration(milliseconds: 500 * attempts));
      } else {
        attempts = 0;
      }
    }

    _total = total > 0 ? total : start;
    _downloaded = start;
    _report(force: true);
  }

  Future<void> _writeStream(
    Stream<List<int>> stream, {
    required String destPath,
    required bool append,
    required CancelToken cancelToken,
  }) async {
    final sink = File(destPath).openWrite(
      mode: append ? FileMode.append : FileMode.write,
    );
    try {
      await for (final chunk in stream) {
        if (cancelToken.isCancelled) {
          throw DioException.requestCancelled(
            requestOptions: RequestOptions(path: destPath),
            reason: 'Download paused',
          );
        }
        sink.add(chunk);
        _downloaded += chunk.length;
        await limiter.throttle(chunk.length);
        _report();
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  // -------------------------------------------------------------- chunked

  Future<void> _downloadChunked({
    required String url,
    required String destPath,
    required Map<String, String> headers,
    required CancelToken cancelToken,
    required int total,
    required int connections,
  }) async {
    final partsDir = Directory('$destPath.parts');
    final metaFile = File('${partsDir.path}/meta.json');

    _ChunkMeta? meta;
    if (await metaFile.exists()) {
      try {
        meta = _ChunkMeta.fromJson(
          jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>,
        );
      } catch (_) {
        meta = null;
      }
    }

    if (meta == null ||
        meta.total != total ||
        meta.connections != connections) {
      if (await partsDir.exists()) await partsDir.delete(recursive: true);
      await partsDir.create(recursive: true);
      meta = _ChunkMeta(total, connections);
      await metaFile.writeAsString(jsonEncode(meta.toJson()));
    }

    await partsDir.create(recursive: true);
    _total = total;

    final chunkSize = (total / connections).ceil();
    final parts = List<File>.generate(
      connections,
      (i) => File('${partsDir.path}/c$i.part'),
    );

    // Count what is already on disk (resume).
    for (final part in parts) {
      if (await part.exists()) _downloaded += await part.length();
    }
    _lastSampleBytes = _downloaded;
    _report(force: true);

    final futures = <Future<void>>[];
    // A local token so one broken chunk can stop the others without marking
    // the whole task as user-paused.
    final chunkToken = CancelToken();
    unawaited(cancelToken.whenCancel.then((_) {
      if (!chunkToken.isCancelled) chunkToken.cancel('paused');
    }));

    for (var i = 0; i < connections; i++) {
      final start = i * chunkSize;
      final end = math.min(start + chunkSize - 1, total - 1);
      if (start > end) continue;
      futures.add(
        _downloadChunk(
          url: url,
          headers: headers,
          part: parts[i],
          start: start,
          end: end,
          cancelToken: chunkToken,
        ),
      );
    }

    try {
      await Future.wait(futures);
    } on _RangeUnsupported {
      // The server lied about supporting ranges. Stop and stream the file in
      // a single request instead of producing a corrupt result.
      if (!chunkToken.isCancelled) chunkToken.cancel('range-unsupported');
      try {
        await Future.wait(futures);
      } catch (_) {}
      if (cancelToken.isCancelled) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: url),
          reason: 'Download paused',
        );
      }
      try {
        await partsDir.delete(recursive: true);
      } catch (_) {}
      _downloaded = 0;
      await _downloadSingle(
        url: url,
        destPath: destPath,
        headers: headers,
        cancelToken: cancelToken,
        knownTotal: total,
      );
      _downloaded = total;
      _report(force: true);
      return;
    } catch (e) {
      if (!chunkToken.isCancelled) chunkToken.cancel('chunk-failed');
      try {
        await Future.wait(futures);
      } catch (_) {}
      rethrow;
    }

    // Merge chunks in order into the final file.
    final out = File(destPath).openWrite();
    try {
      for (final part in parts) {
        if (await part.exists()) {
          await out.addStream(part.openRead());
        }
      }
      await out.flush();
    } finally {
      await out.close();
    }

    final mergedLength = await File(destPath).length();
    if (mergedLength != total) {
      try {
        await File(destPath).delete();
      } catch (_) {}
      throw Exception(
        'اكتمل التحميل بحجم غير صحيح ($mergedLength/$total). سيعاد المحاولة.',
      );
    }

    try {
      await partsDir.delete(recursive: true);
    } catch (_) {}

    _downloaded = total;
    _report(force: true);
  }

  Future<void> _downloadChunk({
    required String url,
    required Map<String, String> headers,
    required File part,
    required int start,
    required int end,
    required CancelToken cancelToken,
  }) async {
    final chunkLength = end - start + 1;
    var attempts = 0;

    while (true) {
      if (cancelToken.isCancelled) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: url),
          reason: 'Download paused',
        );
      }

      var existing = await part.exists() ? await part.length() : 0;
      if (existing >= chunkLength) return;
      existing = existing.clamp(0, chunkLength);

      try {
        final res = await _dio.get<ResponseBody>(
          url,
          options: Options(
            headers: {
              ...headers,
              'Range': 'bytes=${start + existing}-$end',
            },
            responseType: ResponseType.stream,
          ),
          cancelToken: cancelToken,
        );

        final status = res.statusCode ?? 0;
        if (status == 416) {
          // 416 is only valid when this chunk is already complete.
          existing = await part.length();
          if (existing >= chunkLength) return;
          throw const _RangeUnsupported();
        }
        if (status == 200) {
          // The server ignored the Range header, so chunk offsets would be
          // wrong. Abort and let the caller switch to a single stream.
          throw const _RangeUnsupported();
        }
        if (status != 206) {
          throw HttpStatusException(status, _statusMessage(status));
        }

        final stream = res.data?.stream;
        if (stream == null) throw Exception('Empty response');

        final sink = part.openWrite(
          mode: existing > 0 ? FileMode.append : FileMode.write,
        );
        try {
          await for (final data in stream) {
            if (cancelToken.isCancelled) {
              throw DioException.requestCancelled(
                requestOptions: RequestOptions(path: url),
                reason: 'Download paused',
              );
            }
            sink.add(data);
            _downloaded += data.length;
            await limiter.throttle(data.length);
            _report();
          }
          await sink.flush();
        } finally {
          await sink.close();
        }

        existing = await part.length();
        if (existing >= chunkLength) return;
        // A truncated response: retry the remainder.
        throw Exception('Connection closed early');
      } on _RangeUnsupported {
        rethrow;
      } on HttpStatusException {
        rethrow;
      } catch (e) {
        if (e is DioException && CancelToken.isCancel(e)) rethrow;
        attempts++;
        if (attempts >= 5) rethrow;
        await Future.delayed(Duration(milliseconds: 400 * attempts));
      }
    }
  }

  // ------------------------------------------------------------- telemetry

  void _report({bool force = false}) {
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastReport) < const Duration(milliseconds: 350)) {
      return;
    }

    final elapsed = now.difference(_lastSample).inMilliseconds / 1000.0;
    if (elapsed >= 0.5) {
      final delta = _downloaded - _lastSampleBytes;
      final instant = delta / elapsed;
      _speed = instant.isFinite ? instant.clamp(0, double.infinity) : 0;
      _lastSample = now;
      _lastSampleBytes = _downloaded;
    }
    _lastReport = now;

    final progress = _total > 0
        ? (_downloaded / _total).clamp(0.0, 1.0)
        : 0.0;
    final remaining = _total > 0 ? (_total - _downloaded) : 0;
    final eta = (_speed > 0 && remaining > 0)
        ? _formatDuration(Duration(seconds: (remaining / _speed).ceil()))
        : (progress >= 1 ? '00:00' : '--:--');

    _onProgress?.call(
      DownloadTelemetry(
        progress: progress,
        speed: _speed,
        eta: eta,
        downloaded: _downloaded,
        total: _total,
      ),
    );
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes % 60;
    final seconds = d.inSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '${hours.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
  }

  String _statusMessage(int status) {
    switch (status) {
      case 401:
        return 'هذا الرابط يحتاج تسجيل دخول (401).';
      case 403:
        return 'الخادم رفض الطلب (403). جرّب فتح الرابط في المتصفح المدمج.';
      case 404:
        return 'الملف غير موجود (404).';
      case 429:
        return 'طلبات كثيرة جدًا (429). انتظر قليلًا ثم أعد المحاولة.';
      default:
        return 'فشل الاتصال بالخادم (HTTP $status).';
    }
  }

  /// Deletes partial chunks for a task (used when removing the task).
  static Future<void> clean(String destPath) async {
    try {
      final partsDir = Directory('$destPath.parts');
      if (await partsDir.exists()) await partsDir.delete(recursive: true);
      final file = File(destPath);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
