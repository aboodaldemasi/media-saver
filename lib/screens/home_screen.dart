import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../core/theme/app_theme.dart';
import '../core/ui.dart';
import '../models/download_task_model.dart';
import '../providers/download_provider.dart';
import '../widgets/quality_bottom_sheet.dart';
import 'browser_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback? onOpenDownloads;
  final VoidCallback? onOpenSettings;

  const HomeScreen({super.key, this.onOpenDownloads, this.onOpenSettings});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final TextEditingController _urlController = TextEditingController();
  StreamSubscription<List<SharedMediaFile>>? _intentSub;
  bool _processingIntent = false;
  String? _lastClipboard;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkInitialIntent();
    _listenForSharedIntents();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkClipboard());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _intentSub?.cancel();
    _urlController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkClipboard();
    }
  }

  Future<void> _checkInitialIntent() async {
    try {
      final media = await ReceiveSharingIntent.instance.getInitialMedia();
      if (media.isNotEmpty && media.first.path.isNotEmpty) {
        _handleSharedUrl(media.first.path);
      }
    } catch (_) {}
  }

  void _listenForSharedIntents() {
    try {
      _intentSub = ReceiveSharingIntent.instance.getMediaStream().listen(
        (media) {
          if (media.isNotEmpty && media.first.path.isNotEmpty) {
            _handleSharedUrl(media.first.path);
          }
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  void _handleSharedUrl(String url) {
    if (_processingIntent || !mounted) return;
    _processingIntent = true;
    setState(() => _urlController.text = url);
    _analyze();
    Future.delayed(const Duration(milliseconds: 800), () {
      _processingIntent = false;
    });
  }

  Future<void> _checkClipboard() async {
    if (!mounted) return;
    final provider = context.read<DownloadProvider>();
    if (!provider.settings.clipboardWatch) return;
    if (_urlController.text.isNotEmpty) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim();
      if (text == null || text.isEmpty) return;
      if (!_looksLikeUrl(text)) return;
      if (text == _lastClipboard) return;
      _lastClipboard = text;
      if (!mounted) return;
      setState(() => _urlController.text = text);
      showAppSnack(
        context,
        'وجدنا رابطًا في الحافظة',
        icon: Icons.content_paste_go_rounded,
        action: SnackBarAction(label: 'تحليل', onPressed: _analyze),
      );
    } catch (_) {}
  }

  bool _looksLikeUrl(String text) {
    if (text.length > 500 || text.contains(' ')) return false;
    return text.startsWith('http://') ||
        text.startsWith('https://') ||
        RegExp(r'^[\w.-]+\.[a-z]{2,}(/.*)?$', caseSensitive: false)
            .hasMatch(text);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      if (mounted) {
        showAppSnack(context, 'الحافظة فارغة', icon: Icons.content_paste_off);
      }
      return;
    }
    setState(() => _urlController.text = text);
  }

  Future<void> _analyze() async {
    FocusScope.of(context).unfocus();
    final raw = _urlController.text.trim();
    if (raw.isEmpty) {
      showAppSnack(context, 'الصق رابط فيديو أو صوت أولًا', icon: Icons.link_off);
      return;
    }
    var url = raw;
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }

    final provider = context.read<DownloadProvider>();
    provider.clearError();
    await provider.analyzeUrl(url);

    if (!mounted) return;
    final info = provider.currentVideoInfo;
    if (info != null) {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => QualityBottomSheet(videoInfo: info),
      );
    }
  }

  void _openBrowser() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const BrowserScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DownloadProvider>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AuroraBackdrop(subtle: true)),
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(
                    isDark: isDark,
                    onSettings: widget.onOpenSettings,
                  ),
                  const SizedBox(height: 18),
                  const _HeroCard(),
                  const SizedBox(height: 18),
                  _UrlCard(
                    controller: _urlController,
                    analyzing: provider.isAnalyzing,
                    onPaste: _paste,
                    onClear: () => setState(_urlController.clear),
                    onAnalyze: _analyze,
                    onChanged: () => setState(() {}),
                  ),
                  if (provider.errorMessage != null) ...[
                    const SizedBox(height: 14),
                    _ErrorCard(
                      message: provider.errorMessage!,
                      onClose: provider.clearError,
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _QuickAction(
                          icon: Icons.travel_explore_rounded,
                          label: 'المتصفح المدمج',
                          color: AppColors.sky,
                          onTap: _openBrowser,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _QuickAction(
                          icon: Icons.content_paste_go_rounded,
                          label: 'لصق وتحليل',
                          color: AppColors.mint,
                          onTap: () async {
                            await _paste();
                            if (mounted) await _analyze();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  _StatsRow(provider: provider),
                  const SizedBox(height: 22),
                  if (_activeTasks(provider).isNotEmpty) ...[
                    SectionHeader(
                      title: 'قيد التحميل الآن',
                      actionLabel: 'عرض الكل',
                      onAction: widget.onOpenDownloads,
                    ),
                    for (final task in _activeTasks(provider).take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ActiveDownloadTile(
                          task: task,
                          onTap: widget.onOpenDownloads,
                        ),
                      ),
                    const SizedBox(height: 10),
                  ],
                  const SectionHeader(title: 'لماذا MediaSaver؟'),
                  _FeatureGrid(),
                  const SizedBox(height: 18),
                  Center(
                    child: Text(
                      'حمّل المحتوى الذي تملك حقوق استخدامه فقط.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.muted(context),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<DownloadTaskModel> _activeTasks(DownloadProvider p) => p.tasks
      .where((t) =>
          t.status == DownloadStatus.downloading ||
          t.status == DownloadStatus.queued ||
          t.status == DownloadStatus.paused)
      .toList();
}

class _Header extends StatelessWidget {
  final bool isDark;
  final VoidCallback? onSettings;

  const _Header({required this.isDark, this.onSettings});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            gradient: AppColors.heroGradient,
            borderRadius: BorderRadius.circular(15),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.3),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Icon(
            Icons.download_rounded,
            color: Colors.white,
            size: 25,
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'MediaSaver',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
            ),
            Text(
              'سريع • آمن • بدون حدود',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.muted(context),
                  ),
            ),
          ],
        ),
        const Spacer(),
        _CircleIcon(
          icon: isDark
              ? Icons.light_mode_rounded
              : Icons.dark_mode_rounded,
          onTap: () {
            final provider = context.read<DownloadProvider>();
            final next = provider.settings.copy();
            next.themeMode = isDark ? ThemeMode.light : ThemeMode.dark;
            provider.updateSettings(next);
          },
        ),
        const SizedBox(width: 8),
        if (onSettings != null)
          _CircleIcon(icon: Icons.tune_rounded, onTap: onSettings!),
      ],
    );
  }
}

class _CircleIcon extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _CircleIcon({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Icon(icon, size: 20, color: AppColors.muted(context)),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.30),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -40,
            left: -30,
            child: _circle(150, Colors.white.withValues(alpha: 0.10)),
          ),
          Positioned(
            bottom: -70,
            right: -20,
            child: _circle(190, Colors.white.withValues(alpha: 0.08)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.28),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bolt_rounded, color: Colors.white, size: 14),
                      SizedBox(width: 4),
                      Text(
                        'تحميل متعدد الاتصالات',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'حمّل أي فيديو أو صوت\nبسرعة فائقة وبدون تعقيد',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 24,
                    height: 1.35,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'الصق الرابط وسنكشف كل الجودات المتاحة لتحمّلها بالطريقة التي تريد.',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.5,
                    height: 1.6,
                    color: Colors.white.withValues(alpha: 0.86),
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: const [
                    _HeroChip(icon: Icons.hd_rounded, label: '4K / HDR'),
                    _HeroChip(icon: Icons.pause_circle_rounded, label: 'استئناف'),
                    _HeroChip(icon: Icons.speed_rounded, label: '32 اتصال'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _circle(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );
}

class _HeroChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _HeroChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 14),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _UrlCard extends StatelessWidget {
  final TextEditingController controller;
  final bool analyzing;
  final Future<void> Function() onPaste;
  final VoidCallback onClear;
  final Future<void> Function() onAnalyze;
  final VoidCallback onChanged;

  const _UrlCard({
    required this.controller,
    required this.analyzing,
    required this.onPaste,
    required this.onClear,
    required this.onAnalyze,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              IconBadge(
                icon: Icons.link_rounded,
                color: AppColors.primary,
                size: 40,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'رابط التحميل',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              if (controller.text.isNotEmpty)
                IconButton(
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded, size: 20),
                  color: AppColors.muted(context),
                  splashRadius: 20,
                ),
              IconButton(
                onPressed: onPaste,
                tooltip: 'لصق',
                icon: const Icon(Icons.content_paste_rounded, size: 20),
                color: AppColors.primary,
                splashRadius: 20,
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: controller,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.left,
            maxLines: 2,
            minLines: 1,
            onChanged: (_) => onChanged(),
            onSubmitted: (_) => onAnalyze(),
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
            decoration: const InputDecoration(
              hintText: 'https://youtube.com/watch?v=...',
              prefixIcon: Icon(Icons.public_rounded, size: 19),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: GradientButton(
              label: analyzing ? 'جارٍ التحليل...' : 'تحليل الرابط',
              icon: Icons.auto_awesome_rounded,
              loading: analyzing,
              onPressed: analyzing ? null : onAnalyze,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.verified_user_rounded,
                size: 13,
                color: AppColors.muted(context),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  'يدعم YouTube وHLS والروابط المباشرة',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.muted(context),
                      ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          IconBadge(icon: icon, color: color, size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 12,
            color: AppColors.muted(context),
          ),
        ],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  final DownloadProvider provider;

  const _StatsRow({required this.provider});

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Row(
        children: [
          _Stat(
            value: DownloadTaskModel.formatSpeed(provider.totalSpeed),
            label: 'السرعة الآن',
            icon: Icons.speed_rounded,
            color: AppColors.mint,
          ),
          _divider(context),
          _Stat(
            value: '${provider.activeCount}',
            label: 'قيد التحميل',
            icon: Icons.cloud_download_rounded,
            color: AppColors.sky,
          ),
          _divider(context),
          _Stat(
            value: '${provider.completedCount}',
            label: 'مكتمل',
            icon: Icons.check_circle_rounded,
            color: AppColors.success,
          ),
        ],
      ),
    );
  }

  Widget _divider(BuildContext context) => Container(
        width: 1,
        height: 34,
        color: AppColors.border(context),
      );
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  final Color color;

  const _Stat({
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.muted(context),
                  fontSize: 10.5,
                ),
          ),
        ],
      ),
    );
  }
}

class _ActiveDownloadTile extends StatelessWidget {
  final DownloadTaskModel task;
  final VoidCallback? onTap;

  const _ActiveDownloadTile({required this.task, this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = qualityColor(
      task.qualityLabel,
      isAudio: task.isAudioOnly,
      isHls: task.isHls,
    );
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              task.isAudioOnly
                  ? Icons.graphic_eq_rounded
                  : Icons.movie_rounded,
              color: color,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: task.status == DownloadStatus.paused
                        ? task.progress.clamp(0, 1)
                        : task.progress.clamp(0.02, 1),
                    minHeight: 5,
                    backgroundColor:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    valueColor:
                        const AlwaysStoppedAnimation(AppColors.primary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            task.status == DownloadStatus.paused
                ? 'موقوف'
                : '${(task.progress * 100).toStringAsFixed(0)}%',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: task.status == DownloadStatus.paused
                  ? AppColors.amber
                  : AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback onClose;

  const _ErrorCard({required this.message, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.error,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.error,
                    height: 1.5,
                  ),
            ),
          ),
          InkWell(
            onTap: onClose,
            child: const Icon(
              Icons.close_rounded,
              size: 18,
              color: AppColors.error,
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureGrid extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const items = [
      (
        Icons.speed_rounded,
        AppColors.mint,
        'اتصالات متعددة',
        'قسّم الملف على 32 اتصالًا'
      ),
      (
        Icons.hd_rounded,
        AppColors.primary,
        'حتى 4K/HDR',
        'حفاظ على أعلى جودة'
      ),
      (
        Icons.pause_circle_rounded,
        AppColors.coral,
        'إيقاف واستئناف',
        'أكمل حتى بعد إغلاق التطبيق'
      ),
      (
        Icons.tune_rounded,
        AppColors.sky,
        'تحكم كامل',
        'حد السرعة وعدد التنزيلات'
      ),
    ];

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.42,
      children: [
        for (final item in items)
          SoftCard(
            padding: const EdgeInsets.all(13),
            radius: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconBadge(icon: item.$1, color: item.$2, size: 36),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$3,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.$4,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.muted(context),
                            fontSize: 10.5,
                          ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
