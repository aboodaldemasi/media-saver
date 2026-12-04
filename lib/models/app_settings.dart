import 'package:flutter/material.dart';

class AppSettings {
  /// Number of parallel connections per file (Ezoo supports up to 32).
  int maxConnections;

  /// How many files can download at the same time.
  int maxConcurrentDownloads;

  /// Global speed limit in KB/s. 0 means unlimited.
  int speedLimitKBps;

  /// Re-start unfinished downloads when the app opens.
  bool autoResume;

  /// Watch the clipboard for copied links on the home screen.
  bool clipboardWatch;

  /// Show progress notifications.
  bool notificationsEnabled;

  /// Save finished files in the public Downloads folder (Android).
  bool saveToPublicDownloads;

  ThemeMode themeMode;

  AppSettings({
    this.maxConnections = 8,
    this.maxConcurrentDownloads = 3,
    this.speedLimitKBps = 0,
    this.autoResume = true,
    this.clipboardWatch = true,
    this.notificationsEnabled = true,
    this.saveToPublicDownloads = true,
    this.themeMode = ThemeMode.system,
  });

  AppSettings copy() => AppSettings(
    maxConnections: maxConnections,
    maxConcurrentDownloads: maxConcurrentDownloads,
    speedLimitKBps: speedLimitKBps,
    autoResume: autoResume,
    clipboardWatch: clipboardWatch,
    notificationsEnabled: notificationsEnabled,
    saveToPublicDownloads: saveToPublicDownloads,
    themeMode: themeMode,
  );

  Map<String, dynamic> toJson() => {
    'maxConnections': maxConnections,
    'maxConcurrentDownloads': maxConcurrentDownloads,
    'speedLimitKBps': speedLimitKBps,
    'autoResume': autoResume,
    'clipboardWatch': clipboardWatch,
    'notificationsEnabled': notificationsEnabled,
    'saveToPublicDownloads': saveToPublicDownloads,
    'themeMode': themeMode.index,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    maxConnections: (json['maxConnections'] as num?)?.toInt() ?? 8,
    maxConcurrentDownloads:
        (json['maxConcurrentDownloads'] as num?)?.toInt() ?? 3,
    speedLimitKBps: (json['speedLimitKBps'] as num?)?.toInt() ?? 0,
    autoResume: json['autoResume'] as bool? ?? true,
    clipboardWatch: json['clipboardWatch'] as bool? ?? true,
    notificationsEnabled: json['notificationsEnabled'] as bool? ?? true,
    saveToPublicDownloads: json['saveToPublicDownloads'] as bool? ?? true,
    themeMode: ThemeMode
        .values[(json['themeMode'] as num?)?.toInt().clamp(0, 2) ?? 0],
  );
}
