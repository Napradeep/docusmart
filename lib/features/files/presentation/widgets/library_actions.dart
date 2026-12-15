import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_routes.dart';
import '../../../ocr/domain/ocr_models.dart';
import '../../../vault/domain/vault_models.dart';
import '../../../../shared/models/library_models.dart';
import '../../../../shared/widgets/dialogs.dart';
import '../../../../shared/widgets/library_tiles.dart';
import '../bloc/file_operations_bloc.dart';
import '../folder_picker_screen.dart';

/// UI flows for library actions: they ask the user (dialogs, pickers,
/// confirmations), then send an event to [FileOperationsBloc]. No file or
/// database work happens here.
abstract final class LibraryActions {
  static FileOperationsBloc _ops(BuildContext context) =>
      context.read<FileOperationsBloc>();

  static Future<void> createFolder(
    BuildContext context, {
    int? parentId,
  }) async {
    final name = await showTextInputDialog(
      context,
      title: 'New folder',
      label: 'Folder name',
      confirmLabel: 'Create',
    );
    if (name == null || !context.mounted) return;
    _ops(context).add(FolderCreateRequested(name, parentId: parentId));
  }

  static Future<void> renameFolder(BuildContext context, Folder folder) async {
    final name = await showTextInputDialog(
      context,
      title: 'Rename folder',
      label: 'Folder name',
      confirmLabel: 'Rename',
      initialValue: folder.name,
    );
    if (name == null || !context.mounted) return;
    _ops(context).add(FolderRenameRequested(folder.id, name));
  }

  static Future<void> renameDocument(BuildContext context, Document doc) async {
    final name = await showTextInputDialog(
      context,
      title: 'Rename file',
      label: 'File name',
      confirmLabel: 'Rename',
      initialValue: doc.baseName,
      suffixText: doc.extension.isEmpty ? null : '.${doc.extension}',
    );
    if (name == null || !context.mounted) return;
    _ops(context).add(DocumentRenameRequested(doc.id, name));
  }

  static Future<void> move(
    BuildContext context, {
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
    int? currentFolderId,
  }) async {
    final choice = await pickFolder(
      context,
      FolderPickerRequest(
        title: 'Move to',
        actionLabel: 'Move',
        initialFolderId: currentFolderId,
        disabledFolderIds: folderIds,
      ),
    );
    if (choice == null || !context.mounted) return;
    _ops(context).add(
      ItemsMoveRequested(
        documentIds: documentIds,
        folderIds: folderIds,
        targetFolderId: choice.folderId,
      ),
    );
  }

  static Future<void> copy(
    BuildContext context,
    Set<int> documentIds, {
    int? currentFolderId,
  }) async {
    final choice = await pickFolder(
      context,
      FolderPickerRequest(
        title: 'Copy to',
        actionLabel: 'Copy',
        initialFolderId: currentFolderId,
      ),
    );
    if (choice == null || !context.mounted) return;
    _ops(
      context,
    ).add(DocumentsCopyRequested(documentIds, targetFolderId: choice.folderId));
  }

  static void setFavorite(
    BuildContext context,
    Set<int> documentIds, {
    required bool favorite,
  }) =>
      _ops(context).add(FavoriteSetRequested(documentIds, favorite: favorite));

  /// Asks for confirmation, then moves items to the recycle bin.
  /// Returns true if the user confirmed.
  static Future<bool> recycle(
    BuildContext context, {
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
  }) async {
    final count = documentIds.length + folderIds.length;
    final confirmed = await showConfirmDialog(
      context,
      title: count == 1
          ? 'Move to recycle bin?'
          : 'Move $count items to recycle bin?',
      message: folderIds.isEmpty
          ? 'You can restore it from the recycle bin later.'
          : 'Folders are moved with everything inside them. '
                'You can restore them from the recycle bin later.',
      confirmLabel: 'Move to bin',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return false;
    _ops(context).add(
      ItemsRecycleRequested(documentIds: documentIds, folderIds: folderIds),
    );
    return true;
  }

  static void share(BuildContext context, Set<int> documentIds) {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    _ops(context).add(DocumentsShareRequested(documentIds, origin: origin));
  }

  static void openExternally(BuildContext context, Document doc) =>
      _ops(context).add(DocumentOpenExternallyRequested(doc.id));

  static void showDetails(BuildContext context, Document doc) =>
      context.push(AppRoutes.document(doc.id));

  /// Confirms, then opens the vault, which moves the documents in once it
  /// is unlocked (or set up).
  static Future<void> moveToVault(
    BuildContext context,
    Set<int> documentIds,
  ) async {
    final count = documentIds.length;
    final confirmed = await showConfirmDialog(
      context,
      title: count == 1 ? 'Move to vault?' : 'Move $count files to vault?',
      message:
          'The ${count == 1 ? 'file is' : 'files are'} encrypted into the '
          'vault and removed from your library, search and recent files. '
          'Recognised text is deleted.',
      confirmLabel: 'Move to vault',
    );
    if (!confirmed || !context.mounted) return;
    await context.push(AppRoutes.vault, extra: VaultMoveRequest(documentIds));
  }

  /// Bottom sheet with every action for one document.
  static Future<void> showDocumentMenu(BuildContext context, Document doc) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        void run(void Function() action) {
          Navigator.of(sheetContext).pop();
          action();
        }

        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DocumentListTile(document: doc, onTap: () {}),
                const Divider(),
                if (!doc.isDeleted)
                  ListTile(
                    leading: const Icon(Icons.visibility_outlined),
                    title: const Text('Open'),
                    onTap: () =>
                        run(() => context.push(AppRoutes.viewer(doc.id))),
                  ),
                ListTile(
                  leading: const Icon(Icons.open_in_new_rounded),
                  title: const Text('Open with another app'),
                  onTap: () => run(() => openExternally(context, doc)),
                ),
                if (!doc.isDeleted && doc.supportsOcr)
                  ListTile(
                    leading: const Icon(Icons.text_snippet_outlined),
                    title: const Text('Recognise text'),
                    onTap: () =>
                        run(() => context.push(AppRoutes.ocrDocument(doc.id))),
                  ),
                Builder(
                  builder: (tileContext) => ListTile(
                    leading: const Icon(Icons.share_outlined),
                    title: const Text('Share'),
                    onTap: () {
                      share(tileContext, {doc.id});
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                ),
                ListTile(
                  leading: Icon(
                    doc.isFavorite
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                  ),
                  title: Text(
                    doc.isFavorite ? 'Remove from starred' : 'Add to starred',
                  ),
                  onTap: () => run(
                    () => setFavorite(context, {
                      doc.id,
                    }, favorite: !doc.isFavorite),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.drive_file_rename_outline_rounded),
                  title: const Text('Rename'),
                  onTap: () => run(() => renameDocument(context, doc)),
                ),
                ListTile(
                  leading: const Icon(Icons.drive_file_move_outlined),
                  title: const Text('Move'),
                  onTap: () => run(
                    () => move(
                      context,
                      documentIds: {doc.id},
                      currentFolderId: doc.folderId,
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: const Text('Make a copy'),
                  onTap: () => run(
                    () =>
                        copy(context, {doc.id}, currentFolderId: doc.folderId),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text('Details'),
                  onTap: () => run(() => showDetails(context, doc)),
                ),
                if (!doc.isDeleted)
                  ListTile(
                    leading: const Icon(Icons.lock_outline_rounded),
                    title: const Text('Move to vault'),
                    onTap: () => run(() => moveToVault(context, {doc.id})),
                  ),
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text(
                    'Move to recycle bin',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  onTap: () =>
                      run(() => recycle(context, documentIds: {doc.id})),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Bottom sheet with every action for one folder.
  static Future<void> showFolderMenu(BuildContext context, Folder folder) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        void run(void Function() action) {
          Navigator.of(sheetContext).pop();
          action();
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FolderListTile(folder: folder, onTap: () {}),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline_rounded),
                title: const Text('Rename'),
                onTap: () => run(() => renameFolder(context, folder)),
              ),
              ListTile(
                leading: const Icon(Icons.drive_file_move_outlined),
                title: const Text('Move'),
                onTap: () => run(
                  () => move(
                    context,
                    folderIds: {folder.id},
                    currentFolderId: folder.parentId,
                  ),
                ),
              ),
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  'Move to recycle bin',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                onTap: () =>
                    run(() => recycle(context, folderIds: {folder.id})),
              ),
            ],
          ),
        );
      },
    );
  }
}
