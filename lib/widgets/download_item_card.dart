import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

import '../core/theme/app_theme.dart';
import '../core/ui.dart';
import '../models/download_task_model.dart';
import '../services/storage_service.dart';

class DownloadItemCard extends StatelessWidget {
  final DownloadTaskModel task;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onRetry;
  final VoidCallback? onRemove;

  const DownloadItemCard({
    super.key,
    required this.task,
    this.onPause,
    this.onResume,
    this.onRetry,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = qualityColor(
      task.qualityLabel,
      isAudio: task.isAudioOnly,
      isHls: task.isHls,
    );
    final statusColor = _statusColor(task.status);
    final active = task.status == DownloadStatus.downloading;
    final paused = task.status == DownloadStatus.paused;
    final completed = task.status == DownloadStatus.completed;
    final failed = task.status == DownloadStatus.failed;
    final queued = task.status == DownloadStatus.queued;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: active
              ? AppColors.primary.withValues(alpha: 0.40)
              : AppColors.border(context),
          width: active ? 1.4 : 1,
        ),
        boxShadow: active
            ? [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.10),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Thumbnail(task: task, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        StatusPill(
                          label: _statusLabel(task.status),
                          color: statusColor,
                          icon: _statusIcon(task.status),
                        ),
                        StatusPill(
                          label: qualityBadge(task.qualityLabel),
                          color: color,
                          icon: task.isAudioOnly
                              ? Icons.graphic_eq_rounded
                              : Icons.hd_rounded,
                        ),
                        StatusPill(
                          label: task.sizeLabel,
                          color: AppColors.muted(context),
                          icon: Icons.storage_rounded,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 20,
                  color: AppColors.muted(context),
                ),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                onSelected: (value) {
                  if (value == 'remove') onRemove?.call();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'remove',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: AppColors.error,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'إزالة من القائمة',
                          style: TextStyle(color: AppColors.error),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (active || paused || queued) ...[
            const SizedBox(height: 14),
            _Progress(task: task, active: active),
          ],
          if (failed && task.error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: AppColors.error,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      task.error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.error,
                        fontSize: 11,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (completed && task.savedPath != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.folder_rounded,
                  size: 13,
                  color: AppColors.success,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    task.savedPath!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.muted(context),
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _MainButton(
                  task: task,
                  onTap: completed
                      ? () => _openFile(context)
                      : failed
                          ? onRetry
                          : paused || queued
                              ? onResume
                              : active
                                  ? onPause
                                  : null,
                ),
              ),
              if (!completed) ...[
                const SizedBox(width: 8),
                _RoundAction(
                  icon: Icons.delete_outline_rounded,
                  color: AppColors.error,
                  onTap: onRemove,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openFile(BuildContext context) async {
    final path = task.savedPath;
    final uri = task.savedUri;

    // Android public-folder files live in MediaStore. A content:// URI (or an
    // old "Download/MediaSaver/..." label) must be opened through the system
    // so the receiving app is granted read access.
    final isContentUri = uri != null && uri.startsWith('content://');
    final isDownloadsLabel = path != null && path.startsWith('Download/');
    if (Platform.isAndroid && (isContentUri || isDownloadsLabel)) {
      try {
        await StorageService().openSavedFile(
          displayPath: path ?? '',
          uri: isContentUri ? uri : null,
          mimeType: StorageService.mimeTypeFor(task.fileName),
        );
      } on PlatformException catch (e) {
        if (context.mounted) {
          showAppSnack(
            context,
            e.message ?? 'تعذر فتح الملف. قد لا يوجد تطبيق مناسب لعرضه.',
            icon: Icons.error_outline_rounded,
            color: AppColors.error,
          );
        }
      } catch (_) {
        if (context.mounted) {
          showAppSnack(
            context,
            'تعذر فتح الملف.',
            icon: Icons.error_outline_rounded,
            color: AppColors.error,
          );
        }
      }
      return;
    }

    if (path == null) return;
    if (!await File(path).exists()) {
      if (context.mounted) {
        showAppSnack(
          context,
          'الملف غير موجود في المسار المحفوظ.',
          icon: Icons.folder_off_rounded,
          color: AppColors.error,
        );
      }
      return;
    }
    final result = await OpenFilex.open(path);
    if (result.type != ResultType.done && context.mounted) {
      showAppSnack(
        context,
        'تعذر فتح الملف: ${result.message}',
        icon: Icons.error_outline_rounded,
        color: AppColors.error,
      );
    }
  }

  Color _statusColor(DownloadStatus status) => switch (status) {
        DownloadStatus.downloading => AppColors.primary,
        DownloadStatus.paused => AppColors.amber,
        DownloadStatus.completed => AppColors.success,
        DownloadStatus.failed => AppColors.error,
        DownloadStatus.queued => AppColors.sky,
      };

  String _statusLabel(DownloadStatus status) => switch (status) {
        DownloadStatus.downloading => 'جارٍ التحميل',
        DownloadStatus.paused => 'متوقف',
        DownloadStatus.completed => 'مكتمل',
        DownloadStatus.failed => 'فشل',
        DownloadStatus.queued => 'في الانتظار',
      };

  IconData _statusIcon(DownloadStatus status) => switch (status) {
        DownloadStatus.downloading => Icons.downloading_rounded,
        DownloadStatus.paused => Icons.pause_rounded,
        DownloadStatus.completed => Icons.check_circle_rounded,
        DownloadStatus.failed => Icons.error_rounded,
        DownloadStatus.queued => Icons.schedule_rounded,
      };
}

class _Thumbnail extends StatelessWidget {
  final DownloadTaskModel task;
  final Color color;

  const _Thumbnail({required this.task, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: task.thumbnailUrl.isNotEmpty
          ? Image.network(
              task.thumbnailUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _fallback(),
            )
          : _fallback(),
    );
  }

  Widget _fallback() => Center(
        child: Icon(
          task.isAudioOnly ? Icons.graphic_eq_rounded : Icons.movie_rounded,
          color: color,
          size: 25,
        ),
      );
}

class _Progress extends StatelessWidget {
  final DownloadTaskModel task;
  final bool active;

  const _Progress({required this.task, required this.active});

  @override
  Widget build(BuildContext context) {
    final percent = (task.progress * 100).clamp(0, 100);
    return Column(
      children: [
        Row(
          children: [
            Text(
              '${percent.toStringAsFixed(1)}%',
              style: const TextStyle(
                fontFamily: 'Outfit',
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 10),
            if (active && task.speed > 0)
              _Meta(
                icon: Icons.speed_rounded,
                text: DownloadTaskModel.formatSpeed(task.speed),
              ),
            if (active && task.eta != null && task.eta != '--:--')
              _Meta(icon: Icons.timer_outlined, text: 'متبقي ${task.eta}'),
            const Spacer(),
            if (task.totalBytes > 0)
              Text(
                '${DownloadTaskModel.formatBytes(task.downloadedBytes)} / '
                '${DownloadTaskModel.formatBytes(task.totalBytes)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.muted(context),
                      fontSize: 10,
                      fontFamily: 'Outfit',
                    ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(
            value: task.progress.clamp(0.0, 1.0),
            minHeight: 7,
            backgroundColor:
                Theme.of(context).colorScheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation(
              active ? AppColors.primary : AppColors.amber,
            ),
          ),
        ),
      ],
    );
  }
}

class _Meta extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Meta({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: AppColors.muted(context)),
          const SizedBox(width: 3),
          Text(
            text,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 10,
              color: AppColors.muted(context),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _MainButton extends StatelessWidget {
  final DownloadTaskModel task;
  final VoidCallback? onTap;

  const _MainButton({required this.task, this.onTap});

  @override
  Widget build(BuildContext context) {
    final (label, icon, gradient) = switch (task.status) {
      DownloadStatus.downloading => (
          'إيقاف مؤقت',
          Icons.pause_rounded,
          const LinearGradient(colors: [Color(0xFFF5A524), Color(0xFFFF7A59)]),
        ),
      DownloadStatus.paused => (
          'استئناف',
          Icons.play_arrow_rounded,
          AppColors.primaryGradient,
        ),
      DownloadStatus.queued => (
          'في الانتظار...',
          Icons.schedule_rounded,
          const LinearGradient(colors: [Color(0xFF4F8BFF), Color(0xFF00C2A8)]),
        ),
      DownloadStatus.failed => (
          'إعادة المحاولة',
          Icons.refresh_rounded,
          const LinearGradient(colors: [Color(0xFFF0485B), Color(0xFFFF7A59)]),
        ),
      DownloadStatus.completed => (
          'فتح الملف',
          Icons.play_circle_fill_rounded,
          const LinearGradient(colors: [Color(0xFF17B26A), Color(0xFF00C2A8)]),
        ),
    };

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: task.status == DownloadStatus.queued ? null : onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 42,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 18),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const _RoundAction({
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(icon, size: 19, color: color),
        ),
      ),
    );
  }
}
