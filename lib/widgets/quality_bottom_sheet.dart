import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../core/ui.dart';
import '../models/video_info_model.dart';
import '../providers/download_provider.dart';

class QualityBottomSheet extends StatelessWidget {
  final VideoInfoModel videoInfo;

  const QualityBottomSheet({super.key, required this.videoInfo});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border(context),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          'اختر الجودة',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${videoInfo.qualities.length} خيار',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded),
                          splashRadius: 22,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _Preview(info: videoInfo),
                    const SizedBox(height: 18),
                    for (var i = 0; i < videoInfo.qualities.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _QualityCard(
                          quality: videoInfo.qualities[i],
                          isBest: i == 0,
                          onTap: () => _start(context, videoInfo.qualities[i]),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.mint.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.folder_special_rounded,
                            size: 18,
                            color: AppColors.mint,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'تُحفظ الملفات في مجلد Download/MediaSaver على أندرويد، وفي تطبيق الملفات على iOS.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.muted(context),
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _start(BuildContext context, VideoQualityOption quality) {
    context.read<DownloadProvider>().enqueueDownload(videoInfo, quality);
    Navigator.pop(context);
    showAppSnack(
      context,
      'بدأ تحميل ${quality.qualityLabel} — تابع التقدم من تبويب التحميلات',
      icon: Icons.download_done_rounded,
      color: AppColors.success,
    );
  }
}

class _Preview extends StatelessWidget {
  final VideoInfoModel info;

  const _Preview({required this.info});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (info.thumbnailUrl.isNotEmpty)
                  Image.network(
                    info.thumbnailUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _thumbFallback(context),
                    loadingBuilder: (context, child, progress) =>
                        progress == null ? child : _thumbFallback(context),
                  )
                else
                  _thumbFallback(context),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.55),
                        ],
                      ),
                    ),
                  ),
                ),
                if (info.duration.inSeconds > 0)
                  Positioned(
                    bottom: 10,
                    left: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        formatDuration(info.duration),
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  info.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                ),
                if (info.author.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.person_outline_rounded,
                        size: 14,
                        color: AppColors.muted(context),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          info.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: AppColors.muted(context),
                                  ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumbFallback(BuildContext context) => Container(
        color: AppColors.primary.withValues(alpha: 0.12),
        child: const Center(
          child: Icon(
            Icons.play_circle_fill_rounded,
            size: 54,
            color: AppColors.primary,
          ),
        ),
      );
}

class _QualityCard extends StatelessWidget {
  final VideoQualityOption quality;
  final bool isBest;
  final VoidCallback onTap;

  const _QualityCard({
    required this.quality,
    required this.isBest,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = qualityColor(
      quality.qualityLabel,
      isAudio: quality.isAudioOnly,
      isHls: quality.isHls,
    );
    final badge = quality.isAudioOnly
        ? 'AUDIO'
        : quality.isHls
            ? 'HLS'
            : qualityBadge(quality.qualityLabel);

    return Material(
      color: isBest
          ? AppColors.primary.withValues(alpha: 0.06)
          : AppColors.card(context),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isBest
                  ? AppColors.primary.withValues(alpha: 0.55)
                  : AppColors.border(context),
              width: isBest ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Center(
                  child: Text(
                    badge,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: badge.length > 5 ? 10 : 12,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            quality.qualityLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                          ),
                        ),
                        if (isBest)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: const Text(
                              'الأفضل',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _MiniChip(
                          icon: Icons.movie_filter_rounded,
                          text: quality.format,
                        ),
                        _MiniChip(
                          icon: Icons.data_usage_rounded,
                          text: quality.fileSize,
                        ),
                        if (quality.requiresMuxing)
                          const _MiniChip(
                            icon: Icons.merge_type_rounded,
                            text: 'دمج تلقائي',
                          ),
                        if (quality.isHls)
                          const _MiniChip(
                            icon: Icons.stream_rounded,
                            text: 'بث متكيف',
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.28),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.download_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  final IconData icon;
  final String text;

  const _MiniChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.muted(context).withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: AppColors.muted(context)),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: AppColors.muted(context),
            ),
          ),
        ],
      ),
    );
  }
}
