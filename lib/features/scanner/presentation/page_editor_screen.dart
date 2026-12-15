import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/page_models.dart';
import 'bloc/page_editor_bloc.dart';
import 'page_adjust_screen.dart';
import 'widgets/edited_page_image.dart';
import 'widgets/save_pages_dialog.dart';

/// Arrange, rotate, delete and adjust pages, then save. Expects a
/// [PageEditorBloc] above it.
class PageEditorScreen extends StatefulWidget {
  const PageEditorScreen({super.key});

  @override
  State<PageEditorScreen> createState() => _PageEditorScreenState();
}

class _PageEditorScreenState extends State<PageEditorScreen> {
  /// Set once the user agreed to throw the pages away.
  bool _leaving = false;

  PageEditorBloc get _bloc => context.read<PageEditorBloc>();

  Future<void> _confirmLeave() async {
    final state = _bloc.state;
    if (state.status == PageEditorStatus.saving) return;
    final discard = await showConfirmDialog(
      context,
      title: state.workflow == PageWorkflow.scan
          ? 'Discard this scan?'
          : 'Discard these pages?',
      message: 'The pages have not been saved and will be removed.',
      confirmLabel: 'Discard',
      destructive: true,
    );
    if (!discard || !mounted) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop();
    });
  }

  Future<void> _save() async {
    final state = _bloc.state;
    final options = await showSavePagesDialog(
      context,
      workflow: state.workflow,
      pageCount: state.pages.length,
    );
    if (options == null || !mounted) return;
    _bloc.add(
      EditorSaveRequested(
        name: options.name,
        format: options.format,
        folderId: options.folderId,
      ),
    );
  }

  Future<void> _delete(EditablePage page, int index) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete page ${index + 1}?',
      message: 'This page will be removed from the scan.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok && mounted) _bloc.add(EditorPageDeleted(page.id));
  }

  void _onSaved(PageEditorState state) {
    final saved = state.saved!;
    if (saved.format == SaveFormat.pdf) {
      context.showMessage('PDF saved.');
      context.pushReplacement(AppRoutes.viewer(saved.documentIds.first));
    } else {
      final n = saved.documentIds.length;
      context.showMessage(
        n == 1 ? 'Image saved to Files.' : '$n images saved to Files.',
      );
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PageEditorBloc, PageEditorState>(
      listenWhen: (previous, current) =>
          previous.message != current.message ||
          (previous.status != current.status &&
              current.status == PageEditorStatus.saved),
      listener: (context, state) {
        if (state.status == PageEditorStatus.saved) {
          _onSaved(state);
          return;
        }
        final message = state.message;
        if (message != null) {
          context.showMessage(message.text, isError: message.isError);
        }
      },
      builder: (context, state) {
        final pages = state.pages;
        final canSave = pages.isNotEmpty && !state.isBusy;
        return PopScope(
          canPop:
              _leaving ||
              pages.isEmpty ||
              state.status == PageEditorStatus.saved,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmLeave();
          },
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              title: Text(
                pages.length == 1 ? '1 page' : '${pages.length} pages',
              ),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: FilledButton(
                    onPressed: canSave ? _save : null,
                    child: const Text('Save'),
                  ),
                ),
              ],
              bottom: state.status == PageEditorStatus.adding
                  ? const PreferredSize(
                      preferredSize: Size.fromHeight(4),
                      child: LinearProgressIndicator(),
                    )
                  : null,
            ),
            body: Stack(
              children: [
                if (pages.isEmpty)
                  const EmptyStateView(
                    icon: Icons.layers_clear_outlined,
                    title: 'No pages',
                    message: 'Add pages to continue.',
                  )
                else
                  ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.xl,
                    ),
                    itemCount: pages.length,
                    onReorderItem: (from, to) =>
                        _bloc.add(EditorPageMoved(from, to)),
                    itemBuilder: (context, index) {
                      final page = pages[index];
                      return _PageCard(
                        key: ValueKey(page.id),
                        page: page,
                        index: index,
                        enabled: !state.isBusy,
                        onAdjust: () => showPageAdjustScreen(context, page),
                        onRotate: () => _bloc.add(EditorPageRotated(page.id)),
                        onDelete: () => _delete(page, index),
                      );
                    },
                  ),
                if (state.status == PageEditorStatus.saving)
                  _SavingOverlay(
                    progress: state.progress,
                    onCancel: () => _bloc.add(const EditorSaveCancelled()),
                  ),
              ],
            ),
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    if (state.workflow == PageWorkflow.scan) ...[
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: state.isBusy
                              ? null
                              : () => _bloc.add(
                                  const EditorAddPagesRequested(
                                    fromScanner: true,
                                  ),
                                ),
                          icon: const Icon(Icons.add_a_photo_outlined),
                          label: const Text('Scan more'),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                    ],
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: state.isBusy
                            ? null
                            : () => _bloc.add(
                                const EditorAddPagesRequested(
                                  fromScanner: false,
                                ),
                              ),
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: const Text('Add images'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PageCard extends StatelessWidget {
  const _PageCard({
    super.key,
    required this.page,
    required this.index,
    required this.enabled,
    required this.onAdjust,
    required this.onRotate,
    required this.onDelete,
  });

  final EditablePage page;
  final int index;
  final bool enabled;
  final VoidCallback onAdjust;
  final VoidCallback onRotate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final edit = page.edit;
    return Card(
      elevation: 0,
      color: context.colors.surfaceContainerLow,
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onAdjust : null,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              SizedBox(
                width: 84,
                height: 112,
                child: ColoredBox(
                  color: context.colors.surfaceContainerHighest,
                  child: EditedPageImage(path: page.path, edit: edit),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Page ${index + 1}',
                      style: context.textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      edit.hasColorChanges ? edit.filter.label : 'Original',
                      style: context.textTheme.bodySmall?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      children: [
                        IconButton(
                          tooltip: 'Adjust page ${index + 1}',
                          onPressed: enabled ? onAdjust : null,
                          icon: const Icon(Icons.tune_rounded),
                        ),
                        IconButton(
                          tooltip: 'Rotate page ${index + 1}',
                          onPressed: enabled ? onRotate : null,
                          icon: const Icon(Icons.rotate_right_rounded),
                        ),
                        IconButton(
                          tooltip: 'Delete page ${index + 1}',
                          onPressed: enabled ? onDelete : null,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: enabled ? context.colors.error : null,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ReorderableDragStartListener(
                index: index,
                enabled: enabled,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Icon(
                    Icons.drag_handle_rounded,
                    semanticLabel: 'Drag to reorder',
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SavingOverlay extends StatelessWidget {
  const _SavingOverlay({required this.progress, required this.onCancel});

  final SaveProgress? progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black45,
        child: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: SizedBox(
                width: 260,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Saving…', style: context.textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.lg),
                    LinearProgressIndicator(
                      value: p == null || p.total == 0 ? null : p.fraction,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (p != null && p.total > 0)
                      Text(
                        'Step ${p.done} of ${p.total}',
                        style: context.textTheme.bodySmall,
                      ),
                    const SizedBox(height: AppSpacing.md),
                    TextButton(
                      onPressed: onCancel,
                      child: const Text('Cancel'),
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
