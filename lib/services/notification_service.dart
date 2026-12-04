import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../models/download_task_model.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const initSettings = InitializationSettings(android: androidSettings, iOS: iosSettings);

    await _notifications.initialize(initSettings);

    // Create notification channel for Android
    const channel = AndroidNotificationChannel(
      'downloads_channel',
      'Downloads',
      description: 'Download progress notifications',
      importance: Importance.low,
      enableVibration: false,
      playSound: false,
    );

    await _notifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);

    _initialized = true;
  }

  Future<void> requestPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  Future<void> showProgress(DownloadTaskModel task) async {
    if (!_initialized) return;
    await _notifications.show(
      task.id.hashCode,
      'Downloading: ${task.title}',
      '${_formatProgress(task.progress)} • ${_formatSpeed(task.speed)} • ETA: ${task.eta ?? '--:--'}',
      NotificationDetails(
        android: AndroidNotificationDetails(
          'downloads_channel',
          'Downloads',
          channelDescription: 'Download progress notifications',
          importance: Importance.low,
          priority: Priority.low,
          showProgress: true,
          maxProgress: 100,
          progress: (task.progress * 100).round(),
          ongoing: true,
          onlyAlertOnce: true,
          category: AndroidNotificationCategory.progress,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: false,
          presentBadge: true,
          presentSound: false,
        ),
      ),
    );
  }

  Future<void> showCompleted(DownloadTaskModel task) async {
    await _notifications.show(
      task.id.hashCode,
      'Download Complete',
      '${task.title} (${task.qualityLabel})',
      NotificationDetails(
        android: AndroidNotificationDetails(
          'downloads_channel',
          'Downloads',
          channelDescription: 'Download progress notifications',
          importance: Importance.high,
          priority: Priority.high,
          ongoing: false,
          autoCancel: true,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: task.savedPath,
    );
  }

  Future<void> showFailed(DownloadTaskModel task, String error) async {
    await _notifications.show(
      task.id.hashCode,
      'Download Failed',
      '${task.title}: $error',
      NotificationDetails(
        android: AndroidNotificationDetails(
          'downloads_channel',
          'Downloads',
          channelDescription: 'Download progress notifications',
          importance: Importance.high,
          priority: Priority.high,
          ongoing: false,
          autoCancel: true,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );
  }

  Future<void> cancel(String taskId) async {
    await _notifications.cancel(taskId.hashCode);
  }

  String _formatProgress(double progress) {
    return '${(progress * 100).round()}%';
  }

  String _formatSpeed(double bytesPerSecond) {
    if (bytesPerSecond < 1024) return '${bytesPerSecond.toStringAsFixed(0)} B/s';
    if (bytesPerSecond < 1024 * 1024) return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
    return '${(bytesPerSecond / 1024 / 1024).toStringAsFixed(2)} MB/s';
  }
}