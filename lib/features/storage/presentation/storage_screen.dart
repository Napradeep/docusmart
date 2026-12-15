import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/byte_size_extension.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/storage_models.dart';
import 'bloc/storage_bloc.dart';

/// Phone storage and what DocuSmart keeps, by category. Expects a
/// [StorageBloc] above it.
class StorageScreen extends StatelessWidget {
  const StorageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<StorageBloc, StorageState>(
      listenWhen: (previous, current) =>
          (current.clearedBytes != null &&
              current.clearedBytes != previous.clearedBytes) ||
          (current.failure != null && current.failure != previous.failure),
      listener: (context, state) {
        final cleared = state.clearedBytes;
        if (cleared != null) {
          context.showMessage(
            cleared == 0
                ? 'There were no old temporary files to clear.'
                : 'Cleared ${cleared.toReadableSize()}.',
          );
        } else if (state.failure != null &&
            state.status == StorageStatus.success) {
          context.showMessage(state.failure!.message, isError: true);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Storage')),
        body: BlocBuilder<StorageBloc, StorageState>(
          builder: (context, state) {
            final report = state.report;
            return FadeThroughSwitcher(
              child: KeyedSubtree(
                key: ValueKey(state.status),
                child: switch (state.status) {
                  StorageStatus.loading => const LoadingView(
                    label: 'Measuring storage…',
                  ),
                  StorageStatus.failure => ErrorStateView(
                    message:
                        state.failure?.message ??
                        'Storage could not be measured.',
                    onRetry: () => context.read<StorageBloc>().add(
                      const StorageLoadRequested(),
                    ),
                  ),
                  StorageStatus.success => _StorageContent(
                    report: report!,
                    clearing: state.clearing,
                  ),
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StorageContent extends StatelessWidget {
  const _StorageContent({required this.report, required this.clearing});

  final StorageReport report;
  final bool clearing;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<StorageBloc>();
    return RefreshIndicator(
      onRefresh: () async {
        bloc.add(const StorageLoadRequested());
        await bloc.stream.firstWhere((s) => s.status != StorageStatus.loading);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          if (report.deviceTotalBytes != null)
            FadeSlideIn(child: _DeviceCard(report: report)),
          FadeSlideIn(index: 1, child: _AppCard(report: report)),
          FadeSlideIn(
            index: 2,
            child: _Breakdown(report: report, clearing: clearing),
          ),
          const SizedBox(height: AppSpacing.lg),
          FadeSlideIn(
            index: 3,
            child: Text(
              'Sizes are measured on this device. ${AppConstants.appName} '
              'keeps your files in its private storage; deleting a file '
              'from the Recycle bin frees its space.',
              style: context.textTheme.bodySmall?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Colour for each category, from the app palette.
Color _categoryColor(BuildContext context, StorageCategory category) {
  final palette = context.palette;
  return switch (category) {
    StorageCategory.documents => palette.blue,
    StorageCategory.scanned => palette.teal,
    StorageCategory.converted => palette.violet,
    StorageCategory.exports => palette.amber,
    StorageCategory.vault => palette.green,
    StorageCategory.backups => palette.red,
    StorageCategory.database => context.colors.tertiary,
    StorageCategory.temporary => context.colors.outline,
  };
}

/// Phone storage: free, used by other apps, used by DocuSmart.
class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.report});

  final StorageReport report;

  @override
  Widget build(BuildContext context) {
    final total = report.deviceTotalBytes!;
    final free = report.deviceFreeBytes;
    final used = report.deviceUsedBytes;
    final app = report.appBytes;
    final onHero = context.palette.onHero;
    final usedFraction = used == null ? 0.0 : used / total;
    final appFraction = (app / total).clamp(0.0, usedFraction);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        gradient: LinearGradient(
          colors: context.palette.hero,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.smartphone_rounded, color: onHero),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  'Phone storage',
                  style: context.textTheme.titleMedium?.copyWith(color: onHero),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              free == null ? total.toReadableSize() : free.toReadableSize(),
              style: context.textTheme.headlineMedium?.copyWith(color: onHero),
            ),
            Text(
              free == null ? 'total' : 'free of ${total.toReadableSize()}',
              style: context.textTheme.bodyMedium?.copyWith(
                color: onHero.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            _AnimatedBar(
              height: 12,
              background: onHero.withValues(alpha: 0.22),
              segments: [
                (appFraction, context.palette.amber),
                (usedFraction - appFraction, onHero.withValues(alpha: 0.85)),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.lg,
              runSpacing: AppSpacing.sm,
              children: [
                _Legend(
                  color: context.palette.amber,
                  label: '${AppConstants.appName} ${app.toReadableSize()}',
                  textColor: onHero,
                ),
                if (used != null)
                  _Legend(
                    color: onHero.withValues(alpha: 0.85),
                    label:
                        'Other apps & system '
                        '${(used - app).clamp(0, used).toReadableSize()}',
                    textColor: onHero,
                  ),
                if (free != null)
                  _Legend(
                    color: onHero.withValues(alpha: 0.22),
                    label: 'Free ${free.toReadableSize()}',
                    textColor: onHero,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// DocuSmart's total and a bar split by category.
class _AppCard extends StatelessWidget {
  const _AppCard({required this.report});

  final StorageReport report;

  @override
  Widget build(BuildContext context) {
    final app = report.appBytes;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${AppConstants.appName} uses',
                style: context.textTheme.titleSmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                app.toReadableSize(),
                style: context.textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.md),
              _AnimatedBar(
                height: 14,
                background: context.colors.surfaceContainerHighest,
                segments: [
                  for (final (category, bytes) in report.categories)
                    if (bytes > 0 && app > 0)
                      (bytes / app, _categoryColor(context, category)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.report, required this.clearing});

  final StorageReport report;
  final bool clearing;

  @override
  Widget build(BuildContext context) {
    final app = report.appBytes;
    final rows = report.categories;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            AppSpacing.xl,
            AppSpacing.xs,
            AppSpacing.sm,
          ),
          child: Text(
            'WHAT TAKES SPACE',
            style: context.textTheme.labelMedium?.copyWith(
              color: context.colors.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
        ),
        Card(
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const Divider(indent: 72),
                _CategoryRow(
                  category: rows[i].$1,
                  bytes: rows[i].$2,
                  share: app == 0 ? 0 : rows[i].$2 / app,
                  clearing: clearing,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.bytes,
    required this.share,
    required this.clearing,
  });

  final StorageCategory category;
  final int bytes;
  final double share;
  final bool clearing;

  IconData get _icon => switch (category) {
    StorageCategory.documents => Icons.file_upload_rounded,
    StorageCategory.scanned => Icons.document_scanner_rounded,
    StorageCategory.converted => Icons.auto_awesome_rounded,
    StorageCategory.exports => Icons.text_snippet_rounded,
    StorageCategory.vault => Icons.lock_rounded,
    StorageCategory.backups => Icons.backup_rounded,
    StorageCategory.database => Icons.storage_rounded,
    StorageCategory.temporary => Icons.hourglass_bottom_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final color = _categoryColor(context, category);
    final canClear = category == StorageCategory.temporary && bytes > 0;
    final percent = (share * 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: context.palette.tint(color, context.theme.brightness),
              borderRadius: BorderRadius.circular(AppRadius.sm + 2),
            ),
            child: Icon(_icon, color: color, size: 22),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  category.label,
                  style: context.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  category.description,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
                if (canClear)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: clearing
                          ? null
                          : () => context.read<StorageBloc>().add(
                              const StorageClearTemporaryRequested(),
                            ),
                      icon: clearing
                          ? const SizedBox.square(
                              dimension: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.cleaning_services_rounded,
                              size: 18,
                            ),
                      label: const Text('Clear temporary files'),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(bytes.toReadableSize(), style: context.textTheme.titleSmall),
              Text(
                bytes == 0 ? '—' : '${percent < 1 ? '<1' : percent}%',
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.color,
    required this.label,
    required this.textColor,
  });

  final Color color;
  final String label;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.xs + 2),
        Flexible(
          child: Text(
            label,
            style: context.textTheme.labelMedium?.copyWith(color: textColor),
          ),
        ),
      ],
    );
  }
}

/// A rounded bar split into coloured [segments] (fractions of the whole)
/// that grow in when first shown.
class _AnimatedBar extends StatelessWidget {
  const _AnimatedBar({
    required this.height,
    required this.background,
    required this.segments,
  });

  final double height;
  final Color background;
  final List<(double, Color)> segments;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: reduceMotion(context) ? Duration.zero : AppMotion.long,
      curve: AppMotion.enter,
      builder: (context, t, _) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(height / 2),
          child: SizedBox(
            height: height,
            child: ColoredBox(
              color: background,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  var left = 0.0;
                  final bars = <Widget>[];
                  for (final (fraction, color) in segments) {
                    if (fraction <= 0) continue;
                    final w = width * fraction.clamp(0.0, 1.0) * t;
                    bars.add(
                      Positioned(
                        left: left,
                        top: 0,
                        bottom: 0,
                        width: w,
                        child: ColoredBox(color: color),
                      ),
                    );
                    left += w;
                  }
                  return Stack(children: bars);
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
