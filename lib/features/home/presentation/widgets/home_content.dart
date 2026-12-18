import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_routes.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/byte_size_extension.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/widgets/motion.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../domain/home_stats.dart';
import '../bloc/home_bloc.dart';
import 'home_hero_card.dart';
import 'home_section_title.dart';
import 'home_quick_actions.dart';
import 'home_document_section.dart';
import 'home_stat_card.dart';

class HomeContent extends StatelessWidget {
  const HomeContent({super.key, required this.dashboard});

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
          enter(const Padding(padding: sidePadding, child: HomeHeroCard())),
          const SizedBox(height: AppSpacing.lg),
          enter(
            Padding(
              padding: sidePadding,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: HomeStatCard(
                          icon: Icons.description_rounded,
                          accent: context.palette.blue,
                          label: 'Documents',
                          value: AnimatedCount(
                            value: stats.documentCount,
                            style: HomeStatCard.valueStyle(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: HomeStatCard(
                          icon: Icons.folder_rounded,
                          accent: context.palette.amber,
                          label: 'Folders',
                          value: AnimatedCount(
                            value: stats.folderCount,
                            style: HomeStatCard.valueStyle(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  HomeStatCard(
                    onTap: () => context.push(AppRoutes.storage),
                    icon: Icons.pie_chart_rounded,
                    accent: context.palette.teal,
                    label: 'App storage used',
                    value: Text(
                      stats.usedBytes.toReadableSize(),
                      style: HomeStatCard.valueStyle(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          enter(const HomeSectionTitle('Quick actions')),
          enter(const Padding(padding: sidePadding, child: HomeQuickActions())),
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
                HomeDocumentSection(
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
