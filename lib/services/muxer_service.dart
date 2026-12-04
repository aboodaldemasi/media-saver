import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/statistics.dart';

class MuxProgress {
  final double progress; // 0.0 to 1.0
  final String time;
  final double speed; // x factor
  final String bitrate;

  MuxProgress({
    required this.progress,
    required this.time,
    required this.speed,
    required this.bitrate,
  });
}

/// Wraps FFmpegKit for HLS/DASH downloads and audio+video muxing.
class MuxerService {
  final Map<String, int> _sessions = {};

  /// Merges a video-only stream with an audio stream without re-encoding.
  Future<bool> mergeVideoAndAudio({
    required String taskId,
    required String videoPath,
    required String audioPath,
    required String outputPath,
    Duration? totalDuration,
    Function(MuxProgress)? onProgress,
  }) async {
    final args = [
      '-y',
      '-i', videoPath,
      '-i', audioPath,
      '-c:v', 'copy',
      '-c:a', 'aac',
      '-b:a', '192k',
      '-movflags', '+faststart',
      outputPath,
    ];

    final ok = await _run(
      taskId: taskId,
      arguments: args,
      totalDuration: totalDuration,
      onProgress: onProgress,
    );

    if (ok) {
      await _safeDelete(videoPath);
      await _safeDelete(audioPath);
    }
    return ok;
  }

  /// Downloads HLS/M3U8 (or DASH/MPD) into an MP4 using FFmpeg.
  Future<bool> downloadHls({
    required String taskId,
    required String url,
    required String outputPath,
    Map<String, String>? headers,
    Duration? totalDuration,
    Function(MuxProgress)? onProgress,
  }) async {
    final args = <String>[
      '-y',
      ..._headerArguments(headers),
      '-user_agent',
      _userAgent(headers),
      '-i', url,
      '-c', 'copy',
      '-bsf:a', 'aac_adtstoasc',
      '-movflags', '+faststart',
      outputPath,
    ];

    return _run(
      taskId: taskId,
      arguments: args,
      totalDuration: totalDuration,
      onProgress: onProgress,
    );
  }

  Future<bool> downloadDash({
    required String taskId,
    required String url,
    required String outputPath,
    Map<String, String>? headers,
    Duration? totalDuration,
    Function(MuxProgress)? onProgress,
  }) =>
      downloadHls(
        taskId: taskId,
        url: url,
        outputPath: outputPath,
        headers: headers,
        totalDuration: totalDuration,
        onProgress: onProgress,
      );

  Future<bool> _run({
    required String taskId,
    required List<String> arguments,
    Duration? totalDuration,
    Function(MuxProgress)? onProgress,
  }) async {
    final totalMs = totalDuration?.inMilliseconds ?? 0;
    final completion = Completer<void>();

    final session = await FFmpegKit.executeWithArgumentsAsync(
      arguments,
      (session) {
        if (!completion.isCompleted) completion.complete();
      },
      null,
      (Statistics stats) {
        final timeMs = stats.getTime();
        double progress = 0;
        if (totalMs > 0 && timeMs > 0) {
          progress = (timeMs / totalMs).clamp(0.0, 0.99);
        }
        onProgress?.call(
          MuxProgress(
            progress: progress,
            time: _formatMs(timeMs),
            speed: 0,
            bitrate: stats.getBitrate().toStringAsFixed(0),
          ),
        );
      },
    );

    final sessionId = session.getSessionId();
    if (sessionId != null) _sessions[taskId] = sessionId;

    // The async API returns as soon as the session starts; wait for the
    // completion callback before reading the return code, otherwise a
    // successful mux is reported as a failure.
    await completion.future;
    _sessions.remove(taskId);

    final returnCode = await session.getReturnCode();

    if (ReturnCode.isSuccess(returnCode)) {
      onProgress?.call(
        MuxProgress(progress: 1.0, time: '', speed: 0, bitrate: ''),
      );
      return true;
    }

    // Surface the last lines of FFmpeg output so the UI can explain failures.
    final output = await session.getOutput() ?? '';
    if (output.isNotEmpty) {
      lastError = output
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .toList()
          .reversed
          .take(3)
          .toList()
          .reversed
          .join('\n');
    }
    return false;
  }

  /// Last FFmpeg diagnostic message, for display in the UI.
  String? lastError;

  Future<void> cancel(String taskId) async {
    final id = _sessions.remove(taskId);
    if (id != null) {
      await FFmpegKit.cancel(id);
    }
  }

  List<String> _headerArguments(Map<String, String>? headers) {
    if (headers == null || headers.isEmpty) return const [];
    final lines = <String>[];
    for (final entry in headers.entries) {
      final key = entry.key.toLowerCase();
      if (key == 'user-agent' || key == 'host' || key == 'content-length') {
        continue;
      }
      final value = entry.value.replaceAll('\r', ' ').replaceAll('\n', ' ');
      lines.add('${entry.key}: $value');
    }
    if (lines.isEmpty) return const [];
    return ['-headers', '${lines.join('\r\n')}\r\n'];
  }

  String _userAgent(Map<String, String>? headers) {
    if (headers == null) {
      return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
    }
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == 'user-agent') return entry.value;
    }
    return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  }

  Future<void> _safeDelete(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  String _formatMs(int ms) {
    final d = Duration(milliseconds: ms);
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '${h.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
  }

  /// Cleans a title so it is safe on Android, iOS and SD cards while keeping
  /// Arabic / other Unicode letters intact.
  static String sanitizeFileName(String fileName) {
    var name = fileName
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'[\u202A-\u202E\u200E\u200F]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    // Avoid reserved Windows-style device names and trailing dots.
    name = name.replaceAll(RegExp(r'[. ]+$'), '');
    if (name.isEmpty) name = 'media';
    if (name.length > 120) name = name.substring(0, 120).trim();
    return name;
  }

  /// Ensures a usable file name with [extension] (without the dot).
  static String buildFileName(String title, String extension) {
    final safe = sanitizeFileName(title);
    final lower = safe.toLowerCase();
    final ext = extension.toLowerCase();
    if (ext.isNotEmpty && lower.endsWith('.$ext')) return safe;
    return '$safe.$ext';
  }
}
