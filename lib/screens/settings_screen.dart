import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../core/ui.dart';
import '../models/app_settings.dart';
import '../providers/download_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  void _apply(DownloadProvider provider, void Function(AppSettings s) change) {
    final next = provider.settings.copy();
    change(next);
    provider.updateSettings(next);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DownloadProvider>();
    final settings = provider.settings;
    final theme = Theme.of(context);

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AuroraBackdrop(subtle: true)),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
              children: [
                Text(
                  'الإعدادات',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'خصّص تجربة التحميل كما تحب',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.muted(context),
                  ),
                ),
                const SizedBox(height: 18),
                _Section(
                  title: 'التنزيل',
                  icon: Icons.download_rounded,
                  color: AppColors.primary,
                  children: [
                    _SliderSetting(
                      title: 'عدد الاتصالات لكل ملف',
                      subtitle: 'تقسيم الملف على اتصالات متوازية يرفع السرعة',
                      value: settings.maxConnections.toDouble(),
                      min: 1,
                      max: 32,
                      divisions: 31,
                      label: '${settings.maxConnections}',
                      onChanged: (v) => _apply(
                        provider,
                        (s) => s.maxConnections = v.round(),
                      ),
                    ),
                    const _Gap(),
                    _SliderSetting(
                      title: 'عدد الملفات المتزامنة',
                      subtitle: 'كم ملفًا يمكن تحميله في نفس الوقت',
                      value: settings.maxConcurrentDownloads.toDouble(),
                      min: 1,
                      max: 8,
                      divisions: 7,
                      label: '${settings.maxConcurrentDownloads}',
                      onChanged: (v) => _apply(
                        provider,
                        (s) => s.maxConcurrentDownloads = v.round(),
                      ),
                    ),
                    const _Gap(),
                    Text(
                      'حد السرعة العام',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'قيّد سرعة التنزيل إذا كانت الشبكة مشتركة',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.muted(context),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final option in _speedOptions)
                          _ChoiceChip(
                            label: option.$2,
                            selected: settings.speedLimitKBps == option.$1,
                            onTap: () => _apply(
                              provider,
                              (s) => s.speedLimitKBps = option.$1,
                            ),
                          ),
                      ],
                    ),
                    const _Gap(),
                    _SwitchSetting(
                      title: 'الحفظ في مجلد التنزيلات',
                      subtitle: 'أندرويد: Download/MediaSaver — iOS: تطبيق الملفات',
                      icon: Icons.folder_special_rounded,
                      color: AppColors.mint,
                      value: settings.saveToPublicDownloads,
                      onChanged: (v) => _apply(
                        provider,
                        (s) => s.saveToPublicDownloads = v,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _Section(
                  title: 'عام',
                  icon: Icons.tune_rounded,
                  color: AppColors.sky,
                  children: [
                    _SwitchSetting(
                      title: 'استئناف تلقائي',
                      subtitle: 'إكمال التحميلات الناقصة عند فتح التطبيق',
                      icon: Icons.play_circle_rounded,
                      color: AppColors.primary,
                      value: settings.autoResume,
                      onChanged: (v) => _apply(
                        provider,
                        (s) => s.autoResume = v,
                      ),
                    ),
                    const _Gap(),
                    _SwitchSetting(
                      title: 'مراقبة الحافظة',
                      subtitle: 'اقتراح تحليل الرابط المنسوخ تلقائيًا',
                      icon: Icons.content_paste_search_rounded,
                      color: AppColors.coral,
                      value: settings.clipboardWatch,
                      onChanged: (v) => _apply(
                        provider,
                        (s) => s.clipboardWatch = v,
                      ),
                    ),
                    const _Gap(),
                    _SwitchSetting(
                      title: 'إشعارات التقدم',
                      subtitle: 'عرض نسبة التحميل في شريط الإشعارات',
                      icon: Icons.notifications_active_rounded,
                      color: AppColors.amber,
                      value: settings.notificationsEnabled,
                      onChanged: (v) => _apply(
                        provider,
                        (s) => s.notificationsEnabled = v,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _Section(
                  title: 'المظهر',
                  icon: Icons.palette_rounded,
                  color: AppColors.coral,
                  children: [
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.brightness_auto_rounded, size: 18),
                          label: Text('النظام'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_rounded, size: 18),
                          label: Text('فاتح'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_rounded, size: 18),
                          label: Text('داكن'),
                        ),
                      ],
                      selected: {settings.themeMode},
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        textStyle: const WidgetStatePropertyAll(
                          TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        shape: WidgetStatePropertyAll(
                          RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      onSelectionChanged: (value) => _apply(
                        provider,
                        (s) => s.themeMode = value.first,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _Section(
                  title: 'البيانات',
                  icon: Icons.cleaning_services_rounded,
                  color: AppColors.mint,
                  children: [
                    _ActionRow(
                      icon: Icons.done_all_rounded,
                      color: AppColors.success,
                      title: 'حذف المكتملة من القائمة',
                      subtitle: '${provider.completedCount} ملف مكتمل',
                      onTap: provider.completedCount == 0
                          ? null
                          : () async {
                              await provider.clearCompleted();
                              if (context.mounted) {
                                showAppSnack(
                                  context,
                                  'تم حذف المكتملة من القائمة (الملفات باقية على الجهاز).',
                                  icon: Icons.check_circle_rounded,
                                  color: AppColors.success,
                                );
                              }
                            },
                    ),
                    const _Gap(),
                    _ActionRow(
                      icon: Icons.delete_sweep_rounded,
                      color: AppColors.error,
                      title: 'مسح كل السجل',
                      subtitle: 'إيقاف التنزيلات وحذف الملفات المؤقتة',
                      onTap: () => _confirmClearAll(provider),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _AboutCard(),
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    'MediaSaver 2.0.0',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.muted(context),
                    ),
                  ),
                ),
                const SizedBox(height: 90),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const _speedOptions = [
    (0, 'غير محدود'),
    (512, '512 KB'),
    (1024, '1 MB'),
    (2048, '2 MB'),
    (4096, '4 MB'),
    (8192, '8 MB'),
  ];

  Future<void> _confirmClearAll(DownloadProvider provider) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح كل السجل؟'),
        content: const Text(
          'سيتم إيقاف كل التحميلات الجارية وحذف ملفاتها المؤقتة. الملفات المكتملة لن تُحذف من الجهاز.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('مسح'),
          ),
        ],
      ),
    );
    if (ok == true) await provider.clearAll();
  }
}

class _Section extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<Widget> children;

  const _Section({
    required this.title,
    required this.icon,
    required this.color,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(icon: icon, color: color, size: 36),
              const SizedBox(width: 10),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }
}

class _Gap extends StatelessWidget {
  const _Gap();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Divider(color: AppColors.border(context), height: 1),
    );
  }
}

class _SliderSetting extends StatelessWidget {
  final String title;
  final String subtitle;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String label;
  final ValueChanged<double> onChanged;

  const _SliderSetting({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.label,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.muted(context),
                          fontSize: 10.5,
                        ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                label,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _SwitchSetting extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchSetting({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconBadge(icon: icon, color: color, size: 38),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.muted(context),
                      fontSize: 10.5,
                    ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary
              : AppColors.card(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border(context),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? Colors.white : AppColors.muted(context),
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _ActionRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Row(
        children: [
          IconBadge(icon: icon, color: color, size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.muted(context),
                        fontSize: 10.5,
                      ),
                ),
              ],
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

class _AboutCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SoftCard(
      gradient: AppColors.heroGradient,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.download_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'MediaSaver',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'مدير تحميل متعدد الاتصالات',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 10.5,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'يدعم YouTube والروابط المباشرة وبث HLS، مع استئناف ذكي ودمج تلقائي للصوت والصورة. استخدم التطبيق لتحميل المحتوى الذي تملك حقوقه فقط.',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11,
              height: 1.7,
              color: Colors.white.withValues(alpha: 0.88),
            ),
          ),
        ],
      ),
    );
  }
}
