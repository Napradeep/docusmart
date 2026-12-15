import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ads/ad_service.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/byte_size_extension.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/extensions/date_format_extension.dart';
import '../../../shared/models/library_models.dart';
import '../../../shared/widgets/app_logo.dart';
import '../../../shared/widgets/banner_ad_slot.dart';
import '../../../shared/widgets/library_tiles.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/state_views.dart';
import '../../files/presentation/bloc/file_operations_bloc.dart';
import '../../files/presentation/widgets/library_actions.dart';
import '../../scanner/domain/page_models.dart';
import '../../scanner/presentation/bloc/page_capture_bloc.dart';
import '../../scanner/presentation/widgets/page_capture_listener.dart';
import '../domain/home_stats.dart';
import 'bloc/home_bloc.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PageCaptureListener(
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: AppSpacing.lg,
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppLogo(size: 32),
              SizedBox(width: AppSpacing.md),
              Text(AppConstants.appName),
            ],
          ),
        ),
        bottomNavigationBar: const BannerAdSlot(placement: AdPlacement.home),
        body: BlocConsumer<HomeBloc, HomeState>(
          listenWhen: (previous, current) =>
              current.status == HomeStatus.success &&
              current.failure != null &&
              previous.failure != current.failure,
          listener: (context, state) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(state.failure!.message)));
          },
          builder: (context, state) {
            return FadeThroughSwitcher(
              child: KeyedSubtree(
                key: ValueKey(state.status),
                child: switch (state.status) {
                  HomeStatus.initial || HomeStatus.loading => const LoadingView(
                    label: 'Loading library…',
                  ),
                  HomeStatus.failure => ErrorStateView(
                    message:
                        state.failure?.message ??
                        'Could not load your library.',
                    onRetry: () =>
                        context.read<HomeBloc>().add(const HomeLoadRequested()),
                  ),
                  HomeStatus.success => _HomeContent(
                    dashboard: state.dashboard!,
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

class _HomeContent extends StatelessWidget {
  const _HomeContent({required this.dashboard});

  final HomeDashboard dashboard;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<HomeBloc>();
    final stats = dashboard.stats;
    var order = 0;
    Widget enter(Widget child) => FadeSlideIn(index: order++, child: child);
    const sidePadding = EdgeInsets.symmetric(horizontal: AppSpacing.lg);
    return RefreshIndicator(
      onRefresh: () {
        final done = Completer<void>();
        bloc.add(HomeRefreshRequested(onDone: done.complete));
        return done.future;
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(
          top: AppSpacing.sm,
          bottom: AppSpacing.xxl,
        ),
        children: [
          enter(const Padding(padding: sidePadding, child: _HeroCard())),
          const SizedBox(height: AppSpacing.lg),
          enter(
            Padding(
              padding: sidePadding,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _StatCard(
                          icon: Icons.description_rounded,
                          accent: context.palette.blue,
                          label: 'Documents',
                          value: AnimatedCount(
                            value: stats.documentCount,
                            style: _StatCard.valueStyle(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: _StatCard(
                          icon: Icons.folder_rounded,
                          accent: context.palette.amber,
                          label: 'Folders',
                          value: AnimatedCount(
                            value: stats.folderCount,
                            style: _StatCard.valueStyle(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _StatCard(
                    onTap: () => context.push(AppRoutes.storage),
                    icon: Icons.pie_chart_rounded,
                    accent: context.palette.teal,
                    label: 'App storage used',
                    value: Text(
                      stats.usedBytes.toReadableSize(),
                      style: _StatCard.valueStyle(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          enter(const _SectionTitle('Quick actions')),
          enter(const Padding(padding: sidePadding, child: _QuickActions())),
          if (stats.isLibraryEmpty)
            enter(
              const EmptyStateView(
                icon: Icons.inbox_rounded,
                title: 'Your library is empty',
                message:
                    'Import files to get started. They are copied into '
                    'DocuSmart and stay on this device.',
              ),
            ),
          for (final section in [
            (
              title: 'Recent',
              documents: dashboard.recent,
              lastOpened: true,
              openCount: false,
            ),
            (
              title: 'Starred',
              documents: dashboard.starred,
              lastOpened: false,
              openCount: false,
            ),
            (
              title: 'Recently scanned',
              documents: dashboard.recentlyScanned,
              lastOpened: false,
              openCount: false,
            ),
            (
              title: 'Most opened',
              documents: dashboard.mostOpened,
              lastOpened: false,
              openCount: true,
            ),
          ])
            if (section.documents.isNotEmpty)
              enter(
                _Section(
                  title: section.title,
                  documents: section.documents,
                  showLastOpened: section.lastOpened,
                  showOpenCount: section.openCount,
                ),
              ),
        ],
      ),
    );
  }
}

/// Gradient welcome card with the search entry.
class _HeroCard extends StatelessWidget {
  const _HeroCard();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.theme.brightness == Brightness.dark;
    final onHero = palette.onHero;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        gradient: LinearGradient(
          colors: palette.hero,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: palette.hero.first.withValues(alpha: 0.28),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Stack(
          children: [
            // Soft decorative circles.
            Positioned(
              top: -48,
              right: -32,
              child: _Glow(size: 160, color: onHero.withValues(alpha: 0.10)),
            ),
            Positioned(
              bottom: -60,
              right: 56,
              child: _Glow(size: 120, color: onHero.withValues(alpha: 0.07)),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Welcome',
                    style: context.textTheme.headlineSmall?.copyWith(
                      color: onHero,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    AppConstants.tagline,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: onHero.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  const _SearchEntry(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: Text(title, style: context.textTheme.titleMedium),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final capture = context.read<PageCaptureBloc>();
    final busy = context.select<PageCaptureBloc, bool>(
      (b) => b.state.status == PageCaptureStatus.busy,
    );
    final operations = context.read<FileOperationsBloc>();
    final palette = context.palette;
    final actions = [
      (
        Icons.chrome_reader_mode_rounded,
        'Open PDF',
        palette.red,
        () => operations.add(const OpenPdfRequested()),
      ),
      (
        Icons.file_upload_rounded,
        'Import',
        palette.blue,
        () => operations.add(const ImportRequested()),
      ),
      (
        Icons.document_scanner_rounded,
        'Scan',
        palette.teal,
        busy ? null : () => capture.add(const CaptureScanRequested()),
      ),
      (
        Icons.picture_as_pdf_rounded,
        'Create PDF',
        palette.violet,
        busy
            ? null
            : () => capture.add(
                const CapturePickRequested(PageWorkflow.imagesToPdf),
              ),
      ),
      (
        Icons.folder_open_rounded,
        'Browse',
        palette.amber,
        () => context.go(AppRoutes.files),
      ),
      (
        Icons.lock_rounded,
        'Vault',
        palette.green,
        () => context.push(AppRoutes.vault),
      ),
    ];
    // Two rows of three keep labels readable on narrow phones.
    const perRow = 3;
    const gap = AppSpacing.md;
    return Column(
      children: [
        for (var start = 0; start < actions.length; start += perRow) ...[
          if (start > 0) const SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, (icon, label, accent, onPressed))
                    in actions.skip(start).take(perRow).indexed) ...[
                  if (i > 0) const SizedBox(width: gap),
                  Expanded(
                    child: _QuickActionTile(
                      icon: icon,
                      label: label,
                      accent: accent,
                      onPressed: onPressed,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Looks like a search field; opens the search screen.
class _SearchEntry extends StatelessWidget {
  const _SearchEntry();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Search',
      excludeSemantics: true,
      child: Material(
        color: context.theme.brightness == Brightness.dark
            ? context.colors.surfaceContainerHighest
            : context.colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(AppRoutes.search),
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: AppSpacing.lg),
                Icon(Icons.search_rounded, color: context.colors.primary),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'Search documents and text',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.bodyLarge?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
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

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.accent,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final brightness = context.theme.brightness;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: PressableScale(
        enabled: enabled,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.45,
          duration: AppMotion.medium,
          child: Material(
            color: context.colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.lg,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: context.palette.tint(accent, brightness),
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Icon(icon, color: accent),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: context.textTheme.labelLarge,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.documents,
    this.showLastOpened = false,
    this.showOpenCount = false,
  });

  final String title;
  final List<Document> documents;
  final bool showLastOpened;
  final bool showOpenCount;

  @override
  Widget build(BuildContext context) {
    if (documents.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(title),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Material(
            color: context.colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                children: [
                  for (final doc in documents)
                    DocumentListTile(
                      document: doc,
                      subtitle: _subtitle(context, doc),
                      onTap: () => context.push(AppRoutes.viewer(doc.id)),
                      onMore: () =>
                          LibraryActions.showDocumentMenu(context, doc),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  String? _subtitle(BuildContext context, Document doc) {
    if (showOpenCount) {
      return doc.openCount == 1
          ? 'Opened once'
          : 'Opened ${doc.openCount} times';
    }
    final opened = doc.lastAccessedAt;
    if (showLastOpened && opened != null) {
      return 'Opened ${opened.formatDateTime(context)}';
    }
    return null;
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    this.onTap,
    required this.icon,
    required this.accent,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color accent;
  final String label;
  final Widget value;

  /// Makes the card a button that shows details.
  final VoidCallback? onTap;

  static TextStyle? valueStyle(BuildContext context) =>
      context.textTheme.titleLarge;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.palette.tint(accent, context.theme.brightness),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(icon, color: accent),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    value,
                    Text(
                      label,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  color: context.colors.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
