import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';
import '../models/download_task_model.dart';

/// Result of moving a finished file to a user-visible location.
///
/// [displayPath] is what the UI shows (for example
/// `Download/MediaSaver/clip.mp4`). [uri] is only set on Android when the file
/// lives in MediaStore and must be opened through a `content://` URI.
class PublishedFile {
  final String displayPath;
  final String? uri;

  const PublishedFile({required this.displayPath, this.uri});
}

class StorageService {
  static const String _tasksKey = 'download_tasks_v2';
  static const String _settingsKey = 'app_settings_v2';
  static const _channel = MethodChannel('app.ezoo/downloads');

  // ---------------------------------------------------------------- settings

  Future<AppSettings> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_settingsKey);
      if (raw == null || raw.isEmpty) return AppSettings();
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  // ------------------------------------------------------------------- tasks

  Future<void> saveTasks(List<DownloadTaskModel> tasks) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = jsonEncode(tasks.map((t) => t.toJson()).toList());
      await prefs.setString(_tasksKey, jsonString);
    } catch (_) {}
  }

  Future<List<DownloadTaskModel>> loadTasks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_tasksKey);
      if (jsonString == null || jsonString.trim().isEmpty) return [];
      final list = jsonDecode(jsonString) as List<dynamic>;
      return list
          .map((j) => DownloadTaskModel.fromJson(j as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> clearTasks() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tasksKey);
  }

  // --------------------------------------------------------------- locations

  /// Private working directory used for temporary/partial files.
  Future<Directory> workRoot() async {
    Directory? dir;
    try {
      dir = await getExternalStorageDirectory();
    } catch (_) {}
    dir ??= await getApplicationSupportDirectory();
    final downloads = Directory('${dir.path}/downloads');
    if (!await downloads.exists()) await downloads.create(recursive: true);
    return downloads;
  }

  Future<Directory> taskDir(String taskId) async {
    final root = await workRoot();
    final dir = Directory('${root.path}/task_$taskId');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> deleteTaskDir(String taskId) async {
    try {
      final root = await workRoot();
      final dir = Directory('${root.path}/task_$taskId');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  /// Copies a finished file to a user-visible location and returns the label
  /// that should be shown in the UI.
  ///
  /// * Android: public `Download/MediaSaver` folder via MediaStore (no
  ///   permissions needed on Android 10+). Older versions fall back to the
  ///   public Downloads directory with the legacy write permission.
  /// * iOS: the app Documents folder, which is visible in the Files app.
  Future<PublishedFile> publishFile({
    required File source,
    required String fileName,
    required bool preferPublicFolder,
  }) async {
    if (Platform.isAndroid && preferPublicFolder) {
      try {
        final result = await _channel.invokeMethod<dynamic>('saveToDownloads', {
          'srcPath': source.path,
          'fileName': fileName,
          'mimeType': mimeTypeFor(fileName),
        });
        final published = _parsePublished(result);
        if (published != null) {
          try {
            await source.delete();
          } catch (_) {}
          return published;
        }
      } catch (_) {
        // Fall through to the private folder below.
      }
    }

    final dir = await getApplicationDocumentsDirectory();
    if (Platform.isAndroid) {
      final privateDir = Directory('${dir.path}/MediaSaver');
      if (!await privateDir.exists()) await privateDir.create(recursive: true);
      final target = await _uniqueFile(privateDir, fileName);
      await source.copy(target.path);
      try {
        await source.delete();
      } catch (_) {}
      return PublishedFile(displayPath: target.path);
    }

    final target = await _uniqueFile(dir, fileName);
    if (source.path == target.path) {
      return PublishedFile(displayPath: target.path);
    }
    await source.copy(target.path);
    try {
      await source.delete();
    } catch (_) {}
    return PublishedFile(displayPath: target.path);
  }

  PublishedFile? _parsePublished(dynamic result) {
    if (result is Map) {
      final display = result['displayPath']?.toString();
      if (display == null || display.isEmpty) return null;
      final uri = result['uri']?.toString();
      return PublishedFile(
        displayPath: display,
        uri: (uri == null || uri.isEmpty) ? null : uri,
      );
    }
    // Older native implementations returned a bare path string.
    if (result is String && result.isNotEmpty) {
      return PublishedFile(displayPath: result);
    }
    return null;
  }

  /// Opens a file saved by [publishFile].
  ///
  /// Use this for MediaStore entries (content URIs / `Download/...` labels).
  /// Absolute file paths are best opened with `open_filex` instead.
  Future<void> openSavedFile({
    required String displayPath,
    String? uri,
    required String mimeType,
  }) async {
    await _channel.invokeMethod<bool>('openFile', {
      'uri': uri,
      'displayPath': displayPath,
      'fileName': displayPath.split('/').last,
      'mimeType': mimeType,
    });
  }

  Future<File> _uniqueFile(Directory dir, String fileName) async {
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    var candidate = File('${dir.path}/$fileName');
    var i = 1;
    while (await candidate.exists()) {
      candidate = File('${dir.path}/$base ($i)$ext');
      i++;
    }
    return candidate;
  }

  static String mimeTypeFor(String fileName) {
    final ext = fileName.split('.').last.toLowerCase();
    switch (ext) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mkv':
        return 'video/x-matroska';
      case 'webm':
        return 'video/webm';
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
        return 'audio/mp4';
      case 'aac':
        return 'audio/aac';
      case 'opus':
        return 'audio/opus';
      case 'flac':
        return 'audio/flac';
      case 'wav':
        return 'audio/wav';
      default:
        return 'application/octet-stream';
    }
  }
}
