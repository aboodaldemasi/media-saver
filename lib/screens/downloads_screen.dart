import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../core/ui.dart';
import '../models/download_task_model.dart';
import '../providers/download_provider.dart';
import '../widgets/download_item_card.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  DownloadStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DownloadProvider>();
    final theme = Theme.of(context);
    final all = provider.tasks;
    final tasks = _filter == null
        ? all
        : all.where((t) => t.status == _filter).toList();

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AuroraBackdrop(subtle: true)),
          SafeArea(
            bottom: false,
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              'التحميلات',
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 10),
                            if (provider.activeCount > 0)
                              StatusPill(
                                label: '${provider.activeCount} نشط',
                                color: AppColors.mint,
                                icon: Icons.bolt_rounded,
                              ),
                            const Spacer(),
                            if (all.isNotEmpty)
                              PopupMenuButton<String>(
                                icon: Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: AppColors.card(context),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: AppColors.border(context),
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.more_horiz_rounded,
                                    size: 20,
                                    color: AppColors.muted(context),
                                  ),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                onSelected: (value) =>
                                    _onMenu(context, provider, value),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'completed',
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.cleaning_services_rounded,
                                          size: 18,
                                        ),
                                        SizedBox(width: 8),
                                        Text('حذف المكتملة من القائمة'),
                                      ],
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'all',
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.delete_sweep_rounded,
                                          size: 18,
                                          color: AppColors.error,
                                        ),
                                        SizedBox(width: 8),
                                        Text(
                                          'مسح كل القائمة',
                                          style: TextStyle(
                                            color: AppColors.error,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _SummaryCard(provider: provider),
                        const SizedBox(height: 16),
                        _FilterBar(
                          selected: _filter,
                          counts: {
                            null: all.length,
                            DownloadStatus.downloading:
                                all.where((t) => t.status == DownloadStatus.downloading).length,
                            DownloadStatus.queued:
                                all.where((t) => t.status == DownloadStatus.queued).length,
                            DownloadStatus.paused:
                                all.where((t) => t.status == DownloadStatus.paused).length,
                            DownloadStatus.completed:
                                all.where((t) => t.status == DownloadStatus.completed).length,
                            DownloadStatus.failed:
                                all.where((t) => t.status == DownloadStatus.failed).length,
                          },
                          onChanged: (value) =>
                              setState(() => _filter = value),
                        ),
                        const SizedBox(height: 14),
                      ],
                    ),
                  ),
                ),
                if (tasks.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _EmptyState(
                      filtered: _filter != null,
                      onReset: () => setState(() => _filter = null),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
                    sliver: SliverList.builder(
                      itemCount: tasks.length,
                      itemBuilder: (context, index) {
                        final task = tasks[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: DownloadItemCard(
                            task: task,
                            onPause: () =>
                                provider.pauseDownload(task.id),
                            onResume: () =>
                                provider.resumeDownload(task.id),
                            onRetry: () =>
                                provider.retryDownload(task.id),
                            onRemove: () => _confirmRemove(
                              context,
                              provider,
                              task,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 90)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onMenu(
    BuildContext context,
    DownloadProvider provider,
    String value,
  ) async {
    if (value == 'completed') {
      await provider.clearCompleted();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح كل القائمة؟'),
        content: const Text(
          'سيتم إيقاف التنزيلات الجارية وحذف ملفاتها المؤقتة. الملفات المكتملة تبقى على جهازك.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('مسح الكل'),
          ),
        ],
      ),
    );
    if (ok == true) await provider.clearAll();
  }

  Future<void> _confirmRemove(
    BuildContext context,
    DownloadProvider provider,
    DownloadTaskModel task,
  ) async {
    if (task.status == DownloadStatus.completed) {
      await provider.removeDownload(task.id);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إزالة التحميل؟'),
        content: const Text('سيتم حذف الملفات المؤقتة لهذا التحميل.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إزالة'),
          ),
        ],
      ),
    );
    if (ok == true) await provider.removeDownload(task.id);
  }
}

class _SummaryCard extends StatelessWidget {
  final DownloadProvider provider;

  const _SummaryCard({required this.provider});

  @override
  Widget build(BuildContext context) {
    final total = provider.tasks.length;
    final completed = provider.completedCount;
    final progress = total == 0 ? 0.0 : completed / total;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.26),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  provider.activeCount == 0
                      ? 'لا يوجد تحميل نشط'
                      : '${provider.activeCount} تحميل قيد العمل',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'السرعة الحالية ${DownloadTaskModel.formatSpeed(provider.totalSpeed)}',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11.5,
                    color: Colors.white.withValues(alpha: 0.82),
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 6,
                    backgroundColor: Colors.white.withValues(alpha: 0.22),
                    valueColor:
                        const AlwaysStoppedAnimation(Colors.white),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.16),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.28),
              ),
            ),
            child: Center(
              child: Text(
                '$completed/$total',
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  final DownloadStatus? selected;
  final Map<DownloadStatus?, int> counts;
  final ValueChanged<DownloadStatus?> onChanged;

  const _FilterBar({
    required this.selected,
    required this.counts,
    required this.onChanged,
  });

  static const _labels = {
    null: 'الكل',
    DownloadStatus.downloading: 'قيد التحميل',
    DownloadStatus.paused: 'متوقفة',
    DownloadStatus.completed: 'مكتملة',
    DownloadStatus.failed: 'فاشلة',
  };

  @override
  Widget build(BuildContext context) {
    final entries = _labels.entries
        .where((e) => (counts[e.key] ?? 0) > 0 || e.key == null)
        .toList();

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final entry = entries[index];
          final isSelected = selected == entry.key;
          return GestureDetector(
            onTap: () => onChanged(entry.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.primary
                    : AppColors.card(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.border(context),
                ),
              ),
              child: Text(
                '${entry.value} (${counts[entry.key]})',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11.5,
                  fontWeight:
                      isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected
                      ? Colors.white
                      : AppColors.muted(context),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final bool filtered;
  final VoidCallback onReset;

  const _EmptyState({required this.filtered, required this.onReset});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 30, 30, 120),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [
                    AppColors.primary.withValues(alpha: 0.16),
                    AppColors.mint.withValues(alpha: 0.10),
                  ],
                ),
              ),
              child: const Icon(
                Icons.download_for_offline_rounded,
                size: 52,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              filtered ? 'لا توجد تحميلات بهذه الحالة' : 'لا توجد تحميلات بعد',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              filtered
                  ? 'جرّب اختيار فلتر آخر لعرض بقية التحميلات.'
                  : 'اذهب للرئيسية والصق رابط فيديو أو صوت لتبدأ.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.muted(context),
                  ),
            ),
            if (filtered) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onReset,
                icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                label: const Text('إظهار الكل'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
