import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/app_routes.dart';
import '../../core/theme/app_theme.dart';
import '../../features/files/presentation/bloc/file_operations_bloc.dart';
import '../extensions/context_extensions.dart';
import 'motion.dart';

/// Root scaffold with the bottom navigation bar. Each tab keeps its own
/// navigation stack (go_router StatefulShellRoute). Also shows import
/// progress, asks about duplicate imports and opens a PDF picked with
/// Open PDF.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const List<NavigationDestination> destinations = [
    NavigationDestination(
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home_rounded),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.folder_outlined),
      selectedIcon: Icon(Icons.folder_rounded),
      label: 'Files',
    ),
    NavigationDestination(
      icon: Icon(Icons.document_scanner_outlined),
      selectedIcon: Icon(Icons.document_scanner_rounded),
      label: 'Scanner',
    ),
    NavigationDestination(
      icon: Icon(Icons.handyman_outlined),
      selectedIcon: Icon(Icons.handyman_rounded),
      label: 'Tools',
    ),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      selectedIcon: Icon(Icons.settings_rounded),
      label: 'Settings',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<FileOperationsBloc, FileOperationsState>(
          listenWhen: (previous, current) =>
              previous.importPhase != ImportPhase.awaitingDecision &&
              current.importPhase == ImportPhase.awaitingDecision,
          listener: _askAboutDuplicates,
        ),
        BlocListener<FileOperationsBloc, FileOperationsState>(
          listenWhen: (previous, current) =>
              current.openRequest != null &&
              current.openRequest != previous.openRequest,
          listener: (context, state) =>
              context.push(AppRoutes.viewer(state.openRequest!.documentId)),
        ),
      ],
      child: Scaffold(
        body: _TabTransition(
          index: navigationShell.currentIndex,
          child: navigationShell,
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _ImportProgressBar(),
            NavigationBar(
              selectedIndex: navigationShell.currentIndex,
              destinations: destinations,
              onDestinationSelected: (index) => navigationShell.goBranch(
                index,
                // Tapping the active tab returns to that tab's first screen.
                initialLocation: index == navigationShell.currentIndex,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _askAboutDuplicates(
    BuildContext context,
    FileOperationsState state,
  ) async {
    final batch = state.pendingImport;
    if (batch == null) return;
    final ops = context.read<FileOperationsBloc>();
    final duplicates = batch.items.where((i) => i.isDuplicate).toList();
    final total = batch.items.length;
    final choice = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          duplicates.length == 1
              ? 'This file is already in DocuSmart'
              : '${duplicates.length} of $total files are already in DocuSmart',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('These files have exactly the same content:'),
            const SizedBox(height: AppSpacing.sm),
            for (final item in duplicates.take(4))
              Text(
                '• ${item.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            if (duplicates.length > 4)
              Text('• and ${duplicates.length - 4} more'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel import'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Import anyway'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Skip duplicates'),
          ),
        ],
      ),
    );
    if (choice == null) {
      ops.add(const ImportCancelRequested());
    } else {
      ops.add(ImportDuplicatesResolved(importDuplicates: choice));
    }
  }
}

class _ImportProgressBar extends StatelessWidget {
  const _ImportProgressBar();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<FileOperationsBloc>().state;
    final progress = state.importProgress;
    final (label, value, canCancel) = switch (state.importPhase) {
      ImportPhase.idle || ImportPhase.awaitingDecision => (null, null, false),
      ImportPhase.copying => (
        progress == null
            ? 'Importing…'
            : 'Importing ${progress.done} of ${progress.total}…',
        progress == null || progress.total == 0
            ? null
            : progress.done / progress.total,
        true,
      ),
      ImportPhase.saving => ('Saving files…', null, false),
    };
    if (label == null) return const SizedBox.shrink();
    return Material(
      color: context.colors.surfaceContainerHigh,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: value),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Row(
              children: [
                Expanded(child: Text(label)),
                if (canCancel)
                  TextButton(
                    onPressed: () => context.read<FileOperationsBloc>().add(
                      const ImportCancelRequested(),
                    ),
                    child: const Text('Cancel'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Fades the tabs' content in, with a slight scale, when the selected tab
/// changes. The child is the same navigation shell throughout, so every tab
/// keeps its state and scroll position.
class _TabTransition extends StatefulWidget {
  const _TabTransition({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_TabTransition> createState() => _TabTransitionState();
}

class _TabTransitionState extends State<_TabTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.medium,
    value: 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: AppMotion.enter,
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 0.2,
    end: 1,
  ).animate(_curve);
  late final Animation<double> _scale = Tween<double>(
    begin: 0.985,
    end: 1,
  ).animate(_curve);

  @override
  void didUpdateWidget(_TabTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index && !reduceMotion(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: ScaleTransition(scale: _scale, child: widget.child),
    );
  }
}
