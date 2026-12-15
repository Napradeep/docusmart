import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/library_tiles.dart';
import '../../../shared/widgets/state_views.dart';
import 'bloc/folder_picker_bloc.dart';

/// What to ask the folder picker.
final class FolderPickerRequest {
  const FolderPickerRequest({
    required this.title,
    required this.actionLabel,
    this.initialFolderId,
    this.disabledFolderIds = const {},
  });

  final String title;
  final String actionLabel;
  final int? initialFolderId;

  /// Folders that cannot be chosen or opened (for example the folders
  /// being moved).
  final Set<int> disabledFolderIds;
}

/// The chosen destination. [folderId] is null for the top level.
final class FolderChoice {
  const FolderChoice(this.folderId, {this.label = 'Files'});

  final int? folderId;

  /// Display path, for example "Files › Bills".
  final String label;
}

/// Opens the folder picker. Returns null if the user cancelled.
Future<FolderChoice?> pickFolder(
  BuildContext context,
  FolderPickerRequest request,
) => context.push<FolderChoice>(AppRoutes.folderPicker, extra: request);

class FolderPickerScreen extends StatelessWidget {
  const FolderPickerScreen({super.key, required this.request});

  final FolderPickerRequest request;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FolderPickerBloc, FolderPickerState>(
      builder: (context, state) {
        final bloc = context.read<FolderPickerBloc>();
        final parentId = state.path.length >= 2
            ? state.path[state.path.length - 2].id
            : null;
        return PopScope(
          // Back goes up one folder before closing the picker.
          canPop: state.currentFolderId == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) bloc.add(FolderPickerOpened(parentId));
          },
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => context.pop(),
              ),
              title: Text(request.title),
            ),
            body: Column(
              children: [
                _PathBar(state: state),
                const Divider(height: 1),
                Expanded(
                  child: _FolderList(state: state, request: request),
                ),
              ],
            ),
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: FilledButton.icon(
                  onPressed: state.status == FolderPickerStatus.success
                      ? () => context.pop(
                          FolderChoice(
                            state.currentFolderId,
                            label: [
                              'Files',
                              ...state.path.map((f) => f.name),
                            ].join(' › '),
                          ),
                        )
                      : null,
                  icon: const Icon(Icons.check_rounded),
                  label: Text('${request.actionLabel} here'),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PathBar extends StatelessWidget {
  const _PathBar({required this.state});

  final FolderPickerState state;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<FolderPickerBloc>();
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        children: [
          TextButton.icon(
            onPressed: () => bloc.add(const FolderPickerOpened(null)),
            icon: const Icon(Icons.home_outlined, size: 18),
            label: const Text('Files'),
          ),
          for (final folder in state.path) ...[
            Icon(Icons.chevron_right_rounded, color: context.colors.outline),
            TextButton(
              onPressed: () => bloc.add(FolderPickerOpened(folder.id)),
              child: Text(folder.name),
            ),
          ],
        ],
      ),
    );
  }
}

class _FolderList extends StatelessWidget {
  const _FolderList({required this.state, required this.request});

  final FolderPickerState state;
  final FolderPickerRequest request;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<FolderPickerBloc>();
    return switch (state.status) {
      FolderPickerStatus.loading => const LoadingView(),
      FolderPickerStatus.failure => ErrorStateView(
        message: state.failure?.message ?? 'Folders could not be loaded.',
        onRetry: () => bloc.add(const FolderPickerOpened(null)),
      ),
      FolderPickerStatus.success when state.folders.isEmpty =>
        const EmptyStateView(
          icon: Icons.folder_off_outlined,
          title: 'No folders here',
          message: 'You can choose this location.',
        ),
      FolderPickerStatus.success => ListView.builder(
        itemCount: state.folders.length,
        itemBuilder: (context, index) {
          final folder = state.folders[index];
          final disabled = request.disabledFolderIds.contains(folder.id);
          return Opacity(
            opacity: disabled ? 0.4 : 1,
            child: FolderListTile(
              folder: folder,
              subtitle: disabled ? 'Being moved' : null,
              onTap: disabled
                  ? () {}
                  : () => bloc.add(FolderPickerOpened(folder.id)),
            ),
          );
        },
      ),
    };
  }
}
