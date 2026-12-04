import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme/app_theme.dart';
import '../core/ui.dart';
import '../providers/download_provider.dart';
import '../widgets/quality_bottom_sheet.dart';

class BrowserScreen extends StatefulWidget {
  final String? initialUrl;
  const BrowserScreen({super.key, this.initialUrl});

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen>
    with TickerProviderStateMixin {
  InAppWebViewController? _webController;
  final TextEditingController _addressController = TextEditingController();
  final List<DetectedMedia> _detectedMedia = [];
  final FocusNode _addressFocus = FocusNode();

  double _pageProgress = 0;
  bool _desktopMode = false;
  bool _adBlockEnabled = true;
  String _currentPageUrl = '';
  String? _pageTitle;

  late AnimationController _badgeController;
  late Animation<double> _badgeAnimation;

  static const List<String> _adDomains = [
    'googlesyndication.com',
    'doubleclick.net',
    'googleadservices.com',
    'googletagmanager.com',
    'googletagservices.com',
    'adnxs.com',
    'adform.net',
    'rubiconproject.com',
    'pubmatic.com',
    'openx.net',
    'criteo.com',
    'taboola.com',
    'outbrain.com',
    'ads.',
    'analytics.',
    'track.',
    'pixel.',
    'beacon.',
    'stats.',
    'metrics.',
    'matomo.',
    'piwik.',
  ];

  static const List<String> _mediaExtensions = [
    '.mp4',
    '.m3u8',
    '.mpd',
    '.mkv',
    '.webm',
    '.ts',
    '.m4s',
  ];
  static const List<String> _mediaPatterns = [
    '/videoplayback',
    'mime=video',
    'type=video',
    'format=mp4',
  ];

  @override
  void initState() {
    super.initState();
    _currentPageUrl = widget.initialUrl ?? 'https://www.google.com';
    _addressController.text = _currentPageUrl;

    _badgeController = AnimationController(
      duration: const Duration(milliseconds: 420),
      vsync: this,
    );
    _badgeAnimation =
        CurvedAnimation(parent: _badgeController, curve: Curves.elasticOut);
  }

  @override
  void dispose() {
    _badgeController.dispose();
    _addressController.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- detection

  bool _isAdUrl(String url) {
    final lower = url.toLowerCase();
    return _adDomains.any((d) => lower.contains(d));
  }

  bool _isMediaUrl(String url) {
    final lower = url.toLowerCase();
    if (_adBlockEnabled && _isAdUrl(lower)) return false;
    // Skip individual HLS/DASH segments, we only want the playlist.
    if ((lower.contains('.ts') && !lower.contains('.m3u8')) ||
        (lower.contains('.m4s') && !lower.contains('.mpd'))) {
      return false;
    }
    return _mediaExtensions.any((e) => lower.contains(e)) ||
        _mediaPatterns.any((p) => lower.contains(p));
  }

  bool _isMasterPlaylist(String url) {
    final lower = url.toLowerCase();
    return (lower.contains('.m3u8') || lower.contains('.mpd')) &&
        !lower.contains('.ts') &&
        !lower.contains('.m4s');
  }

  /// Removes the byte-range query so the whole file can be downloaded.
  String _cleanMediaUrl(String url) {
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

  void _captureRequest(WebResourceRequest request) {
    final rawUrl = request.url.toString();
    if (!_isMediaUrl(rawUrl)) return;

    final headers = <String, String>{};
    request.headers?.forEach((key, value) {
      headers[key.toLowerCase()] = value;
    });

    final userAgent = headers['user-agent'] ?? '';
    final cookie = headers['cookie'] ?? '';
    var referer = headers['referer'] ?? headers['referrer'] ?? '';
    if (referer.isEmpty) referer = _currentPageUrl;

    // YouTube media requests are scattered `videoplayback` fragments for many
    // itags. They are not playable files, so collapse them into one clean
    // entry that points at the actual watch page and let the extractor list
    // the real qualities.
    if (_isYouTubeCdn(rawUrl)) {
      final target = _youTubeTargetFrom(referer) ??
          _youTubeTargetFrom(_currentPageUrl) ??
          _youTubeTargetFrom(rawUrl);
      if (target == null) return;
      _upsertDetected(
        DetectedMedia(
          url: target,
          referer: target,
          userAgent: userAgent,
          cookie: cookie,
          contentLength: 0,
          contentType: '',
          isMasterPlaylist: false,
          detectedAt: DateTime.now(),
          customTitle: _pageTitle,
        ),
      );
      return;
    }

    final url = _cleanMediaUrl(rawUrl);
    _upsertDetected(
      DetectedMedia(
        url: url,
        referer: referer,
        userAgent: userAgent,
        cookie: cookie,
        contentLength: 0,
        contentType: '',
        isMasterPlaylist: _isMasterPlaylist(url),
        detectedAt: DateTime.now(),
      ),
    );
  }

  /// Adds a media entry or refreshes the URL/headers of an existing one. This
  /// keeps the counter stable while a player requests the same media many
  /// times with different tokens and ranges.
  void _upsertDetected(DetectedMedia media) {
    final index = _detectedMedia.indexWhere(
      (existing) => existing.identityKey == media.identityKey,
    );
    if (index < 0) {
      setState(() => _detectedMedia.insert(0, media));
      _badgeController.forward(from: 0);
      return;
    }
    setState(() => _detectedMedia[index] = media);
  }

  // --------------------------------------------------------------- actions

  void _loadPage(String input) {
    var target = input.trim();
    if (target.isEmpty) return;
    if (!target.startsWith('http://') && !target.startsWith('https://')) {
      if (target.contains('.') && !target.contains(' ')) {
        target = 'https://$target';
      } else {
        target =
            'https://www.google.com/search?q=${Uri.encodeComponent(target)}';
      }
    }
    _addressFocus.unfocus();
    _webController?.loadUrl(urlRequest: URLRequest(url: WebUri(target)));
  }

  Future<void> _openDetectedMedia(DetectedMedia media) async {
    final provider = context.read<DownloadProvider>();
    showAppSnack(
      context,
      'جارٍ تحليل الرابط...',
      icon: Icons.auto_awesome_rounded,
    );
    await provider.analyzeUrl(
      media.url,
      customTitle: media.isYouTube ? media.customTitle : media.title,
      headers: media.headers,
    );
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
    } else if (provider.errorMessage != null) {
      showAppSnack(
        context,
        provider.errorMessage!,
        icon: Icons.error_outline_rounded,
        color: AppColors.error,
      );
    }
  }

  void _showDetectedMediaSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _MediaSheet(
        media: List.of(_detectedMedia),
        onClear: () {
          setState(_detectedMedia.clear);
          Navigator.pop(ctx);
        },
        onSelected: (media) {
          Navigator.pop(ctx);
          _openDetectedMedia(media);
        },
      ),
    );
  }

  void _toggleDesktopMode() {
    setState(() => _desktopMode = !_desktopMode);
    _webController?.reload();
  }

  Future<void> _clearCacheAndCookies() async {
    await CookieManager.instance().deleteAllCookies();
    await InAppWebViewController.clearAllCache();
    if (!mounted) return;
    setState(_detectedMedia.clear);
    showAppSnack(
      context,
      'تم مسح الكاش وملفات تعريف الارتباط',
      icon: Icons.cleaning_services_rounded,
      color: AppColors.success,
    );
  }

  Future<void> _openInExternalBrowser() async {
    final url = _addressController.text.trim();
    if (url.isEmpty) return;
    final uri = Uri.tryParse(
      url.startsWith('http') ? url : 'https://$url',
    );
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasMedia = _detectedMedia.isNotEmpty;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AuroraBackdrop(subtle: true)),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                _BrowserHeader(
                  controller: _addressController,
                  focusNode: _addressFocus,
                  pageTitle: _pageTitle,
                  loading: _pageProgress > 0 && _pageProgress < 1,
                  desktopMode: _desktopMode,
                  adBlock: _adBlockEnabled,
                  onSubmitted: _loadPage,
                  onReload: () => _webController?.reload(),
                  onBack: () async {
                    if (await _webController?.canGoBack() ?? false) {
                      _webController?.goBack();
                    }
                  },
                  onToggleDesktop: _toggleDesktopMode,
                  onMenu: (value) {
                    switch (value) {
                      case 'clear':
                        _clearCacheAndCookies();
                        break;
                      case 'external':
                        _openInExternalBrowser();
                        break;
                      case 'adblock':
                        setState(() => _adBlockEnabled = !_adBlockEnabled);
                        break;
                    }
                  },
                ),
                if (_pageProgress > 0 && _pageProgress < 1)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: _pageProgress,
                      minHeight: 3,
                      backgroundColor: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                      valueColor: const AlwaysStoppedAnimation(
                        AppColors.primary,
                      ),
                    ),
                  ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(22),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        border: Border.all(color: AppColors.border(context)),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(22),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InAppWebView(
                        initialUrlRequest: URLRequest(
                          url: WebUri(_currentPageUrl),
                        ),
                        initialSettings: InAppWebViewSettings(
                          mediaPlaybackRequiresUserGesture: false,
                          allowsInlineMediaPlayback: true,
                          useShouldInterceptRequest: true,
                          javaScriptEnabled: true,
                          domStorageEnabled: true,
                          databaseEnabled: true,
                          cacheEnabled: true,
                          userAgent: _desktopMode
                              ? 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
                                  'AppleWebKit/537.36 (KHTML, like Gecko) '
                                  'Chrome/124.0.0.0 Safari/537.36'
                              : null,
                        ),
                        onWebViewCreated: (controller) {
                          _webController = controller;
                        },
                        shouldInterceptRequest: (controller, request) async {
                          _captureRequest(request);
                          return null;
                        },
                        onLoadStart: (controller, url) {
                          if (!mounted) return;
                          setState(() {
                            _detectedMedia.clear();
                            _pageProgress = 0;
                            if (url != null) {
                              _currentPageUrl = url.toString();
                              _addressController.text = _currentPageUrl;
                            }
                          });
                        },
                        onLoadStop: (controller, url) async {
                          if (!mounted) return;
                          final title = await controller.getTitle();
                          if (!mounted) return;
                          setState(() {
                            _pageTitle = title;
                            _pageProgress = 1;
                          });
                          final target =
                              _youTubeTargetFrom(url?.toString());
                          if (target != null) {
                            _upsertDetected(
                              DetectedMedia(
                                url: target,
                                referer: target,
                                userAgent: '',
                                cookie: '',
                                contentLength: 0,
                                contentType: '',
                                isMasterPlaylist: false,
                                detectedAt: DateTime.now(),
                                customTitle: title,
                              ),
                            );
                          }
                        },
                        onProgressChanged: (controller, progress) {
                          if (!mounted) return;
                          setState(() => _pageProgress = progress / 100);
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: hasMedia
          ? ScaleTransition(
              scale: _badgeAnimation,
              child: _MediaFab(
                count: _detectedMedia.length,
                onTap: _showDetectedMediaSheet,
              ),
            )
          : null,
    );
  }
}

// ---------------------------------------------------------------- header

class _BrowserHeader extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String? pageTitle;
  final bool loading;
  final bool desktopMode;
  final bool adBlock;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onReload;
  final VoidCallback onBack;
  final VoidCallback onToggleDesktop;
  final ValueChanged<String> onMenu;

  const _BrowserHeader({
    required this.controller,
    required this.focusNode,
    required this.pageTitle,
    required this.loading,
    required this.desktopMode,
    required this.adBlock,
    required this.onSubmitted,
    required this.onReload,
    required this.onBack,
    required this.onToggleDesktop,
    required this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(
        children: [
          Row(
            children: [
              _HeaderIcon(
                icon: Icons.arrow_forward_rounded,
                onTap: onBack,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.card(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border(context)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1B2250).withValues(alpha: 0.04),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Icon(
                        Icons.lock_rounded,
                        size: 15,
                        color: AppColors.mint,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: controller,
                          focusNode: focusNode,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.left,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.go,
                          onSubmitted: onSubmitted,
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                            hintText: 'ابحث أو اكتب عنوان الموقع...',
                          ),
                        ),
                      ),
                      if (loading)
                        const Padding(
                          padding: EdgeInsets.only(right: 4),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      IconButton(
                        onPressed: onReload,
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                        color: AppColors.muted(context),
                        splashRadius: 20,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<String>(
                tooltip: 'خيارات',
                onSelected: onMenu,
                icon: Icon(
                  Icons.more_horiz_rounded,
                  color: AppColors.muted(context),
                ),
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'clear',
                    child: _menuItem(
                      Icons.cleaning_services_rounded,
                      'مسح الكاش والكوكيز',
                    ),
                  ),
                  PopupMenuItem(
                    value: 'external',
                    child: _menuItem(
                      Icons.open_in_new_rounded,
                      'فتح في المتصفح الخارجي',
                    ),
                  ),
                  PopupMenuItem(
                    value: 'adblock',
                    child: _menuItem(
                      adBlock ? Icons.block_rounded : Icons.public_rounded,
                      adBlock ? 'إيقاف حجب الإعلانات' : 'تشغيل حجب الإعلانات',
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (pageTitle != null && pageTitle!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.language_rounded,
                  size: 13,
                  color: AppColors.muted(context),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    pageTitle!.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11,
                      color: AppColors.muted(context),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _ModeChip(
                  icon: desktopMode
                      ? Icons.desktop_windows_rounded
                      : Icons.phone_android_rounded,
                  label: desktopMode ? 'سطح المكتب' : 'الهاتف',
                  onTap: onToggleDesktop,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _menuItem(IconData icon, String label) {
    return Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 10),
        Text(label),
      ],
    );
  }
}

class _HeaderIcon extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _HeaderIcon({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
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

class _ModeChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ModeChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: AppColors.primary),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaFab extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _MediaFab({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.36),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.download_rounded,
                  color: Colors.white,
                  size: 21,
                ),
                const SizedBox(width: 8),
                Text(
                  'الوسائط ($count)',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- media sheet

class _MediaSheet extends StatelessWidget {
  final List<DetectedMedia> media;
  final VoidCallback onClear;
  final ValueChanged<DetectedMedia> onSelected;

  const _MediaSheet({
    required this.media,
    required this.onClear,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
            child: Row(
              children: [
                IconBadge(
                  icon: Icons.perm_media_rounded,
                  color: AppColors.primary,
                  size: 42,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'وسائط مكتشفة',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${media.length} عنصر قابل للتحميل',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.muted(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (media.isNotEmpty)
                  TextButton.icon(
                    onPressed: onClear,
                    icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                    label: const Text('مسح'),
                  ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                  splashRadius: 22,
                ),
              ],
            ),
          ),
          Flexible(
            child: media.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(24, 10, 24, 40),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.search_off_rounded,
                          size: 46,
                          color: AppColors.muted(context),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'لم يتم العثور على وسائط بعد.\nشغّل الفيديو في الصفحة ثم أعد المحاولة.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.muted(context),
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: media.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _MediaTile(
                        media: media[i],
                        index: i,
                        onTap: () => onSelected(media[i]),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MediaTile extends StatelessWidget {
  final DetectedMedia media;
  final int index;
  final VoidCallback onTap;

  const _MediaTile({
    required this.media,
    required this.index,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: media.typeColor.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(media.icon, color: media.typeColor, size: 22),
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
                            media.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        StatusPill(
                          label: media.typeBadge,
                          color: media.typeColor,
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      media.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.left,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        color: AppColors.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.download_rounded,
                  color: Colors.white,
                  size: 19,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DetectedMedia {
  final String url;
  final String referer;
  final String userAgent;
  final String cookie;
  final int contentLength;
  final String contentType;
  final bool isMasterPlaylist;
  final DateTime detectedAt;
  final String? customTitle;

  DetectedMedia({
    required this.url,
    required this.referer,
    required this.userAgent,
    required this.cookie,
    required this.contentLength,
    required this.contentType,
    required this.isMasterPlaylist,
    required this.detectedAt,
    this.customTitle,
  });

  bool get isYouTube => _youTubeIdFrom(url) != null;

  /// Stable identity for deduplication. Signed CDN URLs change on every
  /// request, so only the parts that identify the actual media are used.
  String get identityKey {
    final ytId = _youTubeIdFrom(url);
    if (ytId != null) return 'yt:$ytId';
    try {
      final uri = Uri.parse(url);
      final itag = uri.queryParameters['itag'];
      final base = '${uri.scheme}://${uri.host}${uri.path}';
      return itag == null ? base : '$base?itag=$itag';
    } catch (_) {
      return url;
    }
  }

  Map<String, String> get headers {
    final h = <String, String>{};
    if (referer.isNotEmpty) h['Referer'] = referer;
    if (userAgent.isNotEmpty) h['User-Agent'] = userAgent;
    if (cookie.isNotEmpty) h['Cookie'] = cookie;
    return h;
  }

  String get title {
    final custom = customTitle?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    if (isYouTube) return 'فيديو YouTube';
    try {
      final uri = Uri.parse(url);
      final segments =
          uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
      if (segments.isNotEmpty) {
        final last = Uri.decodeComponent(segments.last);
        if (last.length > 3) return last;
      }
      return uri.host.isNotEmpty ? uri.host : 'وسائط';
    } catch (_) {
      return 'وسائط';
    }
  }

  String get subtitle {
    if (isYouTube) {
      return 'تحليل تلقائي • اختر الجودة بعد الضغط';
    }
    final parts = <String>[];
    try {
      final host = Uri.parse(url).host;
      if (host.isNotEmpty) parts.add(host);
    } catch (_) {}
    parts.add(sizeDisplay);
    parts.add(typeBadge);
    return parts.join(' • ');
  }

  String get displayUrl {
    if (url.length > 64) return '${url.substring(0, 61)}...';
    return url;
  }

  String get sizeDisplay {
    if (contentLength <= 0) return 'حجم غير معروف';
    if (contentLength < 1024 * 1024) {
      return '${(contentLength / 1024).toStringAsFixed(1)} KB';
    }
    return '${(contentLength / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  String get typeBadge {
    if (isYouTube) return 'YouTube';
    final lower = url.toLowerCase();
    if (lower.contains('.m3u8')) return 'HLS';
    if (lower.contains('.mpd')) return 'DASH';
    if (lower.contains('.mp4')) return 'MP4';
    if (lower.contains('.mkv')) return 'MKV';
    if (lower.contains('.webm')) return 'WEBM';
    if (lower.contains('/videoplayback')) return 'STREAM';
    return 'MEDIA';
  }

  IconData get icon {
    if (isYouTube) return Icons.play_circle_fill_rounded;
    final lower = url.toLowerCase();
    if (lower.contains('.m3u8') || lower.contains('.mpd')) {
      return Icons.stream_rounded;
    }
    if (lower.contains('.mp3') ||
        lower.contains('audio') ||
        lower.contains('mime=audio')) {
      return Icons.graphic_eq_rounded;
    }
    return Icons.movie_rounded;
  }

  Color get typeColor {
    if (isYouTube) return const Color(0xFFFF0033);
    switch (typeBadge) {
      case 'HLS':
        return const Color(0xFF7C5CFF);
      case 'DASH':
        return const Color(0xFF5A7BFF);
      case 'MP4':
        return AppColors.sky;
      case 'MKV':
        return AppColors.mint;
      case 'WEBM':
        return const Color(0xFF00A9A5);
      case 'STREAM':
        return AppColors.coral;
      default:
        return AppColors.amber;
    }
  }
}

/// Returns the YouTube video id embedded in a watch/short/embed URL, or null.
String? _youTubeIdFrom(String? url) {
  if (url == null || url.trim().isEmpty) return null;
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  String? id;

  if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
    if (uri.pathSegments.isNotEmpty) id = uri.pathSegments.first;
  } else if (host == 'youtube.com' || host.endsWith('.youtube.com')) {
    final path = uri.path.toLowerCase();
    if (path == '/watch' || path == '/watch/') {
      id = uri.queryParameters['v'];
    } else if (path.startsWith('/shorts/') ||
        path.startsWith('/embed/') ||
        path.startsWith('/live/') ||
        path.startsWith('/v/')) {
      final segments = uri.pathSegments;
      if (segments.length > 1) id = segments[1];
    }
  }

  if (id == null) return null;
  return RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) ? id : null;
}

/// Converts any YouTube page/embed URL into a canonical watch URL.
String? _youTubeTargetFrom(String? url) {
  final id = _youTubeIdFrom(url);
  return id == null ? null : 'https://www.youtube.com/watch?v=$id';
}

bool _isYouTubeCdn(String url) {
  final lower = url.toLowerCase();
  if (lower.contains('/videoplayback')) return true;
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return host == 'googlevideo.com' || host.endsWith('.googlevideo.com');
}
