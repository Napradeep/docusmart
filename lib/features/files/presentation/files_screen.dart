import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_failure.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/models/document_enums.dart';
import '../../../shared/models/library_models.dart';
import '../../../shared/widgets/file_type_visuals.dart';
import '../../../shared/widgets/library_tiles.dart';
import '../../../shared/widgets/state_views.dart';
import 'bloc/file_operations_bloc.dart';
import 'bloc/files_bloc.dart';
import 'widgets/library_actions.dart';

class FilesScreen extends StatelessWidget {
  const FilesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<FilesBloc>().state;
    final bloc = context.read<FilesBloc>();
    return PopScope(
      // Back first leaves selection mode.
      canPop: !state.isSelecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) bloc.add(const FilesSelectionCleared());
      },
      child: Scaffold(
        appBar: state.isSelecting
            ? _SelectionAppBar(state: state)
            : _BrowseAppBar(state: state),
        body: _FilesBody(state: state),
        floatingActionButton:
            state.isSelecting || state.status == FilesStatus.failure
            ? null
            : FloatingActionButton.extended(
                onPressed: () => _showAddMenu(context, bloc.folderId),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add'),
              ),
      ),
    );
  }

  static Future<void> _showAddMenu(BuildContext context, int? folderId) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.file_upload_outlined),
              title: const Text('Import files'),
              subtitle: const Text('Copies files into DocuSmart'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.read<FileOperationsBloc>().add(
                  ImportRequested(folderId: folderId),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('New folder'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                LibraryActions.createFolder(context, parentId: folderId);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _BrowseAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _BrowseAppBar({required this.state});

  final FilesState state;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<FilesBloc>();
    final isGrid = state.viewMode == FileViewMode.grid;
    return AppBar(
      title: Text(state.folder?.name ?? 'Files'),
      actions: [
        IconButton(
          tooltip: 'Search',
          icon: const Icon(Icons.search_rounded),
          onPressed: () => context.push(AppRoutes.search),
        ),
        IconButton(
          tooltip: isGrid ? 'List view' : 'Grid view',
          icon: Icon(
            isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded,
          ),
          onPressed: () => bloc.add(
            FilesViewModeChanged(
              isGrid ? FileViewMode.list : FileViewMode.grid,
            ),
          ),
        ),
        _SortButton(sort: state.sort),
        PopupMenuButton<String>(
          tooltip: 'More options',
          onSelected: (value) {
            switch (value) {
              case 'select':
                bloc.add(const FilesSelectAllRequested());
              case 'bin':
                context.push(AppRoutes.recycleBin);
            }
          },
          itemBuilder: (_) => [
            if (!state.isEmpty)
              const PopupMenuItem(value: 'select', child: Text('Select all')),
            const PopupMenuItem(value: 'bin', child: Text('Recycle bin')),
          ],
        ),
      ],
    );
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({required this.sort});

  final FileSort sort;

  static const _labels = {
    SortField.name: 'Name',
    SortField.date: 'Date added',
    SortField.size: 'Size',
    SortField.type: 'Type',
  };

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<FilesBloc>();
    return PopupMenuButton<Object>(
      tooltip: 'Sort',
      icon: const Icon(Icons.sort_rounded),
      onSelected: (value) {
        if (value is SortField) {
          bloc.add(
            FilesSortChanged(FileSort(field: value, ascending: sort.ascending)),
          );
        } else if (value is bool) {
          bloc.add(
            FilesSortChanged(FileSort(field: sort.field, ascending: value)),
          );
        }
      },
      itemBuilder: (_) => [
        for (final entry in _labels.entries)
          CheckedPopupMenuItem<Object>(
            value: entry.key,
            checked: sort.field == entry.key,
            child: Text(entry.value),
          ),
        const PopupMenuDivider(),
        CheckedPopupMenuItem<Object>(
          value: true,
          checked: sort.ascending,
          child: const Text('Ascending'),
        ),
        CheckedPopupMenuItem<Object>(
          value: false,
          checked: !sort.ascending,
          child: const Text('Descending'),
        ),
      ],
    );
  }
}

class _SelectionAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _SelectionAppBar({required this.state});

  final FilesState state;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<FilesBloc>();
    final docIds = state.selectedDocumentIds;
    final folderIds = state.selectedFolderIds;
    final onlyDocuments = folderIds.isEmpty;
    final allStarred = state.selectedDocuments.every((d) => d.isFavorite);

    void done() => bloc.add(const FilesSelectionCleared());

    return AppBar(
      leading: IconButton(
        tooltip: 'Cancel selection',
        icon: const Icon(Icons.close_rounded),
        onPressed: done,
      ),
      title: Text('${state.selectionCount} selected'),
      actions: [
        if (onlyDocuments)
          Builder(
            builder: (buttonContext) => IconButton(
              tooltip: 'Share',
              icon: const Icon(Icons.share_outlined),
              onPressed: () {
                LibraryActions.share(buttonContext, docIds);
                done();
              },
            ),
          ),
        IconButton(
          tooltip: 'Move',
          icon: const Icon(Icons.drive_file_move_outlined),
          onPressed: () async {
            await LibraryActions.move(
              context,
              documentIds: docIds,
              folderIds: folderIds,
              currentFolderId: bloc.folderId,
            );
            done();
          },
        ),
        IconButton(
          tooltip: 'Move to recycle bin',
          icon: const Icon(Icons.delete_outline_rounded),
          onPressed: () async {
            final confirmed = await LibraryActions.recycle(
              context,
              documentIds: docIds,
              folderIds: folderIds,
            );
            if (confirmed) done();
          },
        ),
        PopupMenuButton<String>(
          tooltip: 'More options',
          onSelected: (value) async {
            switch (value) {
              case 'all':
                bloc.add(const FilesSelectAllRequested());
              case 'star':
                LibraryActions.setFavorite(
                  context,
                  docIds,
                  favorite: !allStarred,
                );
                done();
              case 'copy':
                await LibraryActions.copy(
                  context,
                  docIds,
                  currentFolderId: bloc.folderId,
                );
                done();
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'all', child: Text('Select all')),
            if (onlyDocuments)
              PopupMenuItem(
                value: 'star',
                child: Text(
                  allStarred ? 'Remove from starred' : 'Add to starred',
                ),
              ),
            if (onlyDocuments)
              const PopupMenuItem(value: 'copy', child: Text('Make a copy')),
          ],
        ),
      ],
    );
  }
}

class _FilesBody extends StatelessWidget {
  const _FilesBody({required this.state});

  final FilesState state;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<FilesBloc>();
    return switch (state.status) {
      FilesStatus.initial || FilesStatus.loading
          when state.documents.isEmpty && state.folders.isEmpty =>
        const LoadingView(),
      FilesStatus.failure when state.failure is NotFoundFailure =>
        ErrorStateView(
          title: 'Folder not found',
          message: 'This folder was deleted or moved to the recycle bin.',
          onRetry: () => context.go(AppRoutes.files),
        ),
      FilesStatus.failure => ErrorStateView(
        message: state.failure?.message ?? 'Files could not be loaded.',
        onRetry: () => bloc.add(const FilesStarted()),
      ),
      _ => NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.extentAfter < 400 &&
              state.hasMore &&
              !state.loadingMore) {
            bloc.add(const FilesNextPageRequested());
          }
          return false;
        },
        child: CustomScrollView(
          slivers: [
            if (state.breadcrumbs.isNotEmpty)
              SliverToBoxAdapter(child: _Breadcrumbs(path: state.breadcrumbs)),
            SliverToBoxAdapter(child: _FilterChips(selected: state.filter)),
            if (state.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyFolder(state: state),
              )
            else ...[
              if (state.viewMode == FileViewMode.list)
                _ListSliver(state: state)
              else
                _GridSliver(state: state),
              SliverToBoxAdapter(
                child: state.loadingMore
                    ? const Padding(
                        padding: EdgeInsets.all(AppSpacing.lg),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : const SizedBox(height: 96),
              ),
            ],
          ],
        ),
      ),
    };
  }
}

class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({required this.path});

  final List<Folder> path;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        children: [
          // Reversed so the current folder stays visible on long paths.
          for (final (index, folder) in path.indexed.toList().reversed) ...[
            TextButton(
              onPressed: index == path.length - 1
                  ? null
                  : () => context.go(AppRoutes.folder(folder.id)),
              child: Text(folder.name),
            ),
            Icon(Icons.chevron_right_rounded, color: context.colors.outline),
          ],
          TextButton.icon(
            onPressed: () => context.go(AppRoutes.files),
            icon: const Icon(Icons.home_outlined, size: 18),
            label: const Text('Files'),
          ),
        ],
      ),
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.selected});

  final DocumentFileType? selected;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<FilesBloc>();
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        children: [
          ChoiceChip(
            label: const Text('All'),
            selected: selected == null,
            onSelected: (_) => bloc.add(const FilesFilterChanged(null)),
          ),
          for (final type in DocumentFileType.values) ...[
            const SizedBox(width: AppSpacing.sm),
            ChoiceChip(
              avatar: Icon(type.icon, size: 18),
              label: Text(type.label),
              selected: selected == type,
              onSelected: (_) =>
                  bloc.add(FilesFilterChanged(selected == type ? null : type)),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyFolder extends StatelessWidget {
  const _EmptyFolder({required this.state});

  final FilesState state;

  @override
  Widget build(BuildContext context) {
    final filter = state.filter;
    if (filter != null) {
      return EmptyStateView(
        icon: filter.icon,
        title: 'No ${filter.label} files here',
        action: OutlinedButton(
          onPressed: () =>
              context.read<FilesBloc>().add(const FilesFilterChanged(null)),
          child: const Text('Show all files'),
        ),
      );
    }
    return EmptyStateView(
      icon: Icons.folder_open_outlined,
      title: state.folder == null ? 'No files yet' : 'This folder is empty',
      message: 'Import files from your device or create a folder.',
      action: FilledButton.icon(
        onPressed: () => context.read<FileOperationsBloc>().add(
          ImportRequested(folderId: context.read<FilesBloc>().folderId),
        ),
        icon: const Icon(Icons.file_upload_outlined),
        label: const Text('Import files'),
      ),
    );
  }
}

/// Shared tap behaviour for list and grid items.
mixin _ItemHandlers {
  void onFolderTap(BuildContext context, FilesState state, Folder folder) {
    if (state.isSelecting) {
      context.read<FilesBloc>().add(FilesFolderSelectionToggled(folder.id));
    } else {
      context.push(AppRoutes.folder(folder.id));
    }
  }

  void onDocumentTap(BuildContext context, FilesState state, Document doc) {
    if (state.isSelecting) {
      context.read<FilesBloc>().add(FilesDocumentSelectionToggled(doc.id));
    } else {
      context.push(AppRoutes.viewer(doc.id));
    }
  }
}

class _ListSliver extends StatelessWidget with _ItemHandlers {
  const _ListSliver({required this.state});

  final FilesState state;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<FilesBloc>();
    final folders = state.folders;
    final docs = state.documents;
    return SliverList.builder(
      itemCount: folders.length + docs.length,
      itemBuilder: (context, index) {
        if (index < folders.length) {
          final folder = folders[index];
          return FolderListTile(
            key: ValueKey('folder-${folder.id}'),
            folder: folder,
            selected: state.selectedFolderIds.contains(folder.id),
            onTap: () => onFolderTap(context, state, folder),
            onLongPress: () => bloc.add(FilesFolderSelectionToggled(folder.id)),
            onMore: state.isSelecting
                ? null
                : () => LibraryActions.showFolderMenu(context, folder),
          );
        }
        final doc = docs[index - folders.length];
        return DocumentListTile(
          key: ValueKey('doc-${doc.id}'),
          document: doc,
          selected: state.selectedDocumentIds.contains(doc.id),
          onTap: () => onDocumentTap(context, state, doc),
          onLongPress: () => bloc.add(FilesDocumentSelectionToggled(doc.id)),
          onMore: state.isSelecting
              ? null
              : () => LibraryActions.showDocumentMenu(context, doc),
        );
      },
    );
  }
}

class _GridSliver extends StatelessWidget with _ItemHandlers {
  const _GridSliver({required this.state});

  final FilesState state;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<FilesBloc>();
    final folders = state.folders;
    final docs = state.documents;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 180,
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
          childAspectRatio: 0.95,
        ),
        itemCount: folders.length + docs.length,
        itemBuilder: (context, index) {
          if (index < folders.length) {
            final folder = folders[index];
            return LibraryGridCard.folder(
              key: ValueKey('folder-${folder.id}'),
              folder: folder,
              selected: state.selectedFolderIds.contains(folder.id),
              onTap: () => onFolderTap(context, state, folder),
              onLongPress: () =>
                  bloc.add(FilesFolderSelectionToggled(folder.id)),
              onMore: state.isSelecting
                  ? null
                  : () => LibraryActions.showFolderMenu(context, folder),
            );
          }
          final doc = docs[index - folders.length];
          return LibraryGridCard.document(
            key: ValueKey('doc-${doc.id}'),
            document: doc,
            selected: state.selectedDocumentIds.contains(doc.id),
            onTap: () => onDocumentTap(context, state, doc),
            onLongPress: () => bloc.add(FilesDocumentSelectionToggled(doc.id)),
            onMore: state.isSelecting
                ? null
                : () => LibraryActions.showDocumentMenu(context, doc),
          );
        },
      ),
    );
  }
}
