import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/errors/app_failure.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/byte_size_extension.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/models/library_models.dart';
import '../../../shared/widgets/library_tiles.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/pdf_tool_models.dart';
import '../domain/table_extractor.dart';
import '../domain/text_insights.dart';
import 'bloc/pdf_tool_bloc.dart';

part 'pdf_convert_options.dart';
part 'pdf_edit_options.dart';
part 'pdf_insight_options.dart';
part 'pdf_stamp_options.dart';

/// One PDF tool: choose the PDF(s), set options, run. Expects a
/// [PdfToolBloc] above it.
class PdfToolScreen extends StatelessWidget {
  const PdfToolScreen({super.key, required this.tool});

  final PdfTool tool;

  @override
  Widget build(BuildContext context) {
    return BlocListener<PdfToolBloc, PdfToolState>(
      listenWhen: (previous, current) =>
          (current.result != null && current.result != previous.result) ||
          (current.failure != null && current.failure != previous.failure),
      listener: (context, state) {
        final result = state.result;
        if (result != null) {
          _showResult(context, result);
        } else if (state.failure case CancelledFailure()) {
          context.showMessage('Cancelled. Nothing was saved.');
        } else if (state.failure != null) {
          context.showMessage(state.failure!.message, isError: true);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(tool.title)),
        body: BlocBuilder<PdfToolBloc, PdfToolState>(
          buildWhen: (previous, current) =>
              previous.status != current.status ||
              previous.documents != current.documents ||
              previous.selectedIds != current.selectedIds ||
              previous.info != current.info,
          builder: (context, state) {
            if (state.status == PdfToolStatus.loading) {
              return const LoadingView(label: 'Loading your PDFs…');
            }
            if (state.documents.isEmpty) {
              return tool.usesWordFiles
                  ? const EmptyStateView(
                      icon: Icons.description_rounded,
                      title: 'No Word files yet',
                      message:
                          'Import a Word (.docx) or text (.txt) file first.',
                    )
                  : const EmptyStateView(
                      icon: Icons.picture_as_pdf_rounded,
                      title: 'No PDFs yet',
                      message:
                          'Import, scan or create a PDF first. PDF tools work '
                          'with the PDFs in your library.',
                    );
            }
            return switch (tool) {
              PdfTool.merge => const _MergeBody(),
              PdfTool.fromWord => const _FromWordBody(),
              _ => _SingleBody(tool: tool),
            };
          },
        ),
        bottomNavigationBar: const _BusyBar(),
      ),
    );
  }

  void _showResult(BuildContext context, PdfToolResult result) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final firstId = result.documentIds.isEmpty
        ? null
        : result.documentIds.first;
    // Taken now: Open may be tapped after this screen has closed.
    final router = GoRouter.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(result.message),
          duration: const Duration(seconds: 6),
          // A message with a button would otherwise stay until dismissed
          // and cover the save button. Screen reader users keep it, so
          // they can reach Open.
          persist: MediaQuery.accessibleNavigationOf(context),
          action: firstId == null
              ? null
              : SnackBarAction(
                  label: 'Open',
                  onPressed: () => router.push(AppRoutes.viewer(firstId)),
                ),
        ),
      );
  }
}

/// Progress while a job runs, with a Cancel button. A step already inside
/// PDFium finishes first, so the button shows "Stopping…" until it does.
class _BusyBar extends StatefulWidget {
  const _BusyBar();

  @override
  State<_BusyBar> createState() => _BusyBarState();
}

class _BusyBarState extends State<_BusyBar> {
  bool _stopping = false;

  @override
  Widget build(BuildContext context) {
    final working = context.select<PdfToolBloc, bool>(
      (b) => b.state.status == PdfToolStatus.working,
    );
    if (!working) _stopping = false;
    return AnimatedSize(
      duration: AppMotion.medium,
      child: working
          ? SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const LinearProgressIndicator(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.xs,
                      AppSpacing.sm,
                      AppSpacing.xs,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _stopping
                                ? 'Stopping…'
                                : 'Working… Keep DocuSmart open.',
                            style: context.textTheme.bodyMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: _stopping
                              ? null
                              : () {
                                  setState(() => _stopping = true);
                                  context.read<PdfToolBloc>().add(
                                    const PdfToolCancelRequested(),
                                  );
                                },
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Text(
        text,
        style: context.textTheme.bodyMedium?.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Text(
        text.toUpperCase(),
        style: context.textTheme.labelMedium?.copyWith(
          color: context.colors.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Merge

class _MergeBody extends StatefulWidget {
  const _MergeBody();

  @override
  State<_MergeBody> createState() => _MergeBodyState();
}

class _MergeBodyState extends State<_MergeBody> {
  final _name = TextEditingController(text: 'Merged');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PdfToolBloc>().state;
    final bloc = context.read<PdfToolBloc>();
    final selected = [
      for (final id in state.selectedIds) ?state.documentById(id),
    ];
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.xl),
            children: [
              const _Hint(
                'Tick the PDFs to combine. Drag them to change the order.',
              ),
              if (selected.isNotEmpty) ...[
                const _SectionLabel('Merge order'),
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: (from, to) =>
                      bloc.add(PdfToolSelectionReordered(from, to)),
                  children: [
                    for (final (i, doc) in selected.indexed)
                      ListTile(
                        key: ValueKey('order-${doc.id}'),
                        leading: CircleAvatar(
                          radius: 14,
                          child: Text(
                            '${i + 1}',
                            style: context.textTheme.labelMedium,
                          ),
                        ),
                        title: Text(
                          doc.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: ReorderableDragStartListener(
                          index: i,
                          child: const Icon(Icons.drag_handle_rounded),
                        ),
                      ),
                  ],
                ),
              ],
              const _SectionLabel('Your PDFs'),
              for (final doc in state.documents)
                CheckboxListTile(
                  key: ValueKey('pick-${doc.id}'),
                  value: state.selectedIds.contains(doc.id),
                  onChanged: state.busy
                      ? null
                      : (_) => bloc.add(PdfToolDocumentToggled(doc.id)),
                  secondary: FileTypeBadge(document: doc),
                  title: Text(
                    doc.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    documentSubtitle(context, doc),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
        _ActionPanel(
          children: [
            TextField(
              controller: _name,
              enabled: !state.busy,
              decoration: const InputDecoration(
                labelText: 'New file name',
                suffixText: '.pdf',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              onPressed: state.busy || state.selectedIds.length < 2
                  ? null
                  : () => bloc.add(PdfToolMergeRequested(_name.text)),
              icon: const Icon(Icons.merge_rounded),
              label: Text(
                state.selectedIds.length < 2
                    ? 'Choose at least 2 PDFs'
                    : 'Merge ${state.selectedIds.length} PDFs',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Bottom area with the tool's main action.
class _ActionPanel extends StatelessWidget {
  const _ActionPanel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------- Single-PDF tools

class _SingleBody extends StatelessWidget {
  const _SingleBody({required this.tool});

  final PdfTool tool;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PdfToolBloc>().state;
    final info = state.info;
    if (state.status == PdfToolStatus.inspecting) {
      return const LoadingView(label: 'Opening PDF…');
    }
    if (info == null) return _DocumentPicker(documents: state.documents);
    return FadeSlideIn(
      child: switch (tool) {
        PdfTool.split => _SplitOptions(info: info),
        PdfTool.organize => _OrganizeOptions(info: info),
        PdfTool.toImages => _ImagesOptions(info: info),
        PdfTool.unlock => _UnlockOptions(info: info),
        PdfTool.watermark => _WatermarkOptionsView(info: info),
        PdfTool.pageNumbers => _PageNumberOptionsView(info: info),
        PdfTool.sign => _SignOptionsView(info: info),
        PdfTool.compress => _CompressOptionsView(info: info),
        PdfTool.toWord => _ToWordOptionsView(info: info),
        PdfTool.keyPoints => _KeyPointsView(info: info),
        PdfTool.ask => _AskView(info: info),
        PdfTool.edit => _EditOptionsView(info: info),
        PdfTool.toExcel => _ToExcelView(info: info),
        PdfTool.merge || PdfTool.fromWord => const SizedBox.shrink(),
      },
    );
  }
}

class _DocumentPicker extends StatelessWidget {
  const _DocumentPicker({required this.documents});

  final List<Document> documents;

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const _Hint('Choose a PDF.'),
        for (final doc in documents)
          DocumentListTile(
            key: ValueKey('single-${doc.id}'),
            document: doc,
            onTap: () =>
                context.read<PdfToolBloc>().add(PdfToolDocumentPicked(doc.id)),
          ),
      ],
    );
  }
}

/// The chosen PDF, with a button to choose another.
class _ChosenDocument extends StatelessWidget {
  const _ChosenDocument({required this.info});

  final PdfInfo info;

  @override
  Widget build(BuildContext context) {
    final pages = info.pageCount == 0
        ? 'Password-protected'
        : info.pageCount == 1
        ? '1 page'
        : '${info.pageCount} pages';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        0,
      ),
      child: Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          leading: Icon(
            info.isEncrypted
                ? Icons.lock_rounded
                : Icons.picture_as_pdf_rounded,
            color: context.palette.red,
          ),
          title: Text(info.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(pages),
          trailing: TextButton(
            onPressed: context.select<PdfToolBloc, bool>((b) => b.state.busy)
                ? null
                : () => context.read<PdfToolBloc>().add(
                    const PdfToolDocumentPicked(null),
                  ),
            child: const Text('Change'),
          ),
        ),
      ),
    );
  }
}

/// Shown when a tool cannot open a PDF that needs a password.
class _NeedsUnlock extends StatelessWidget {
  const _NeedsUnlock();

  @override
  Widget build(BuildContext context) {
    return const _Hint(
      'This PDF is password-protected. Use Unlock PDF to save a copy '
      'without the password, then use this tool on that copy.',
    );
  }
}

class _SplitOptions extends StatefulWidget {
  const _SplitOptions({required this.info});

  final PdfInfo info;

  @override
  State<_SplitOptions> createState() => _SplitOptionsState();
}

class _SplitOptionsState extends State<_SplitOptions> {
  final _ranges = TextEditingController();
  bool _everyPage = true;

  @override
  void dispose() {
    _ranges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PdfToolBloc>().state;
    final info = widget.info;
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              _ChosenDocument(info: info),
              if (info.pageCount == 0)
                const _NeedsUnlock()
              else ...[
                const _SectionLabel('How to split'),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                  ),
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Every page')),
                      ButtonSegment(value: false, label: Text('Page ranges')),
                    ],
                    selected: {_everyPage},
                    onSelectionChanged: state.busy
                        ? null
                        : (value) => setState(() => _everyPage = value.first),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_everyPage)
                  _Hint('Saves ${info.pageCount} PDFs, one for each page.')
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: TextField(
                      controller: _ranges,
                      enabled: !state.busy,
                      keyboardType: TextInputType.text,
                      decoration: InputDecoration(
                        labelText: 'Pages',
                        hintText: 'For example 1-3, 5, 8-${info.pageCount}',
                        helperText: 'Each range becomes its own PDF.',
                        errorText: state.inputError,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (info.pageCount > 0)
          _ActionPanel(
            children: [
              FilledButton.icon(
                onPressed: state.busy
                    ? null
                    : () => context.read<PdfToolBloc>().add(
                        PdfToolSplitRequested(
                          everyPage: _everyPage,
                          ranges: _ranges.text,
                        ),
                      ),
                icon: const Icon(Icons.call_split_rounded),
                label: const Text('Split PDF'),
              ),
            ],
          ),
      ],
    );
  }
}

class _OrganizeOptions extends StatelessWidget {
  const _OrganizeOptions({required this.info});

  final PdfInfo info;

  @override
  Widget build(BuildContext context) {
    if (info.pageCount == 0) {
      return ListView(
        children: [
          _ChosenDocument(info: info),
          const _NeedsUnlock(),
        ],
      );
    }
    final bloc = context.read<PdfToolBloc>();
    final state = context.watch<PdfToolBloc>().state;
    final pages = state.pages;
    return Column(
      children: [
        _ChosenDocument(info: info),
        const _Hint(
          'Drag to reorder. Rotate or remove pages, then save a copy. '
          'The original stays as it is.',
        ),
        Expanded(
          child: _FileDocumentBuilder(
            path: info.path,
            builder: (context, document) => ReorderableListView.builder(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              buildDefaultDragHandles: false,
              itemCount: pages.length,
              onReorderItem: (from, to) => bloc.add(PdfToolPageMoved(from, to)),
              itemBuilder: (context, index) {
                final spec = pages[index];
                return _PageRow(
                  key: ValueKey('page-${spec.sourceIndex}'),
                  index: index,
                  spec: spec,
                  document: document,
                  busy: state.busy,
                  canRemove: pages.length > 1,
                );
              },
            ),
          ),
        ),
        _ActionPanel(
          children: [
            FilledButton.icon(
              onPressed: state.busy
                  ? null
                  : () => bloc.add(const PdfToolOrganizeRequested()),
              icon: const Icon(Icons.save_rounded),
              label: Text(
                pages.length == 1
                    ? 'Save copy with 1 page'
                    : 'Save copy with ${pages.length} pages',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PageRow extends StatelessWidget {
  const _PageRow({
    super.key,
    required this.index,
    required this.spec,
    required this.document,
    required this.busy,
    required this.canRemove,
  });

  final int index;
  final PageSpec spec;
  final PdfDocument? document;
  final bool busy;
  final bool canRemove;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<PdfToolBloc>();
    final doc = document;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xs,
      ),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: const Padding(
                  padding: EdgeInsets.all(AppSpacing.sm),
                  child: Icon(Icons.drag_indicator_rounded),
                ),
              ),
              SizedBox(
                width: 64,
                height: 84,
                child: Center(
                  child: AnimatedRotation(
                    turns: spec.quarterTurns / 4,
                    duration: AppMotion.medium,
                    curve: AppMotion.enter,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: context.colors.outlineVariant,
                        ),
                      ),
                      child: SizedBox(
                        width: 56,
                        height: 76,
                        child: doc == null
                            ? const ColoredBox(color: Colors.white)
                            : PdfPageView(
                                document: doc,
                                pageNumber: spec.sourceIndex + 1,
                                maximumDpi: 72,
                                backgroundColor: Colors.white,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Page ${spec.sourceIndex + 1}',
                      style: context.textTheme.titleSmall,
                    ),
                    if (spec.quarterTurns != 0)
                      Text(
                        'Rotated ${spec.quarterTurns * 90}°',
                        style: context.textTheme.bodySmall?.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Rotate page ${spec.sourceIndex + 1}',
                onPressed: busy
                    ? null
                    : () => bloc.add(PdfToolPageRotated(index)),
                icon: const Icon(Icons.rotate_right_rounded),
              ),
              IconButton(
                tooltip: 'Remove page ${spec.sourceIndex + 1}',
                onPressed: busy || !canRemove
                    ? null
                    : () => bloc.add(PdfToolPageRemoved(index)),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImagesOptions extends StatefulWidget {
  const _ImagesOptions({required this.info});

  final PdfInfo info;

  @override
  State<_ImagesOptions> createState() => _ImagesOptionsState();
}

class _ImagesOptionsState extends State<_ImagesOptions> {
  ImageQuality _quality = ImageQuality.standard;

  @override
  Widget build(BuildContext context) {
    final busy = context.select<PdfToolBloc, bool>((b) => b.state.busy);
    final info = widget.info;
    final count = info.pageCount;
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              _ChosenDocument(info: info),
              if (count == 0)
                const _NeedsUnlock()
              else ...[
                const _SectionLabel('Image quality'),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                  ),
                  child: SegmentedButton<ImageQuality>(
                    segments: [
                      for (final q in ImageQuality.values)
                        ButtonSegment(
                          value: q,
                          label: Text('${q.label} (${q.dpi} dpi)'),
                        ),
                    ],
                    selected: {_quality},
                    onSelectionChanged: busy
                        ? null
                        : (value) => setState(() => _quality = value.first),
                  ),
                ),
                const _Hint(
                  'High quality makes sharper but larger images. The images '
                  'are added to the same folder as the PDF.',
                ),
              ],
            ],
          ),
        ),
        if (count > 0)
          _ActionPanel(
            children: [
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () => context.read<PdfToolBloc>().add(
                        PdfToolImagesRequested(_quality),
                      ),
                icon: const Icon(Icons.image_rounded),
                label: Text(count == 1 ? 'Save 1 image' : 'Save $count images'),
              ),
            ],
          ),
      ],
    );
  }
}

class _UnlockOptions extends StatefulWidget {
  const _UnlockOptions({required this.info});

  final PdfInfo info;

  @override
  State<_UnlockOptions> createState() => _UnlockOptionsState();
}

class _UnlockOptionsState extends State<_UnlockOptions> {
  final _password = TextEditingController();
  bool _hidden = true;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit() =>
      context.read<PdfToolBloc>().add(PdfToolUnlockRequested(_password.text));

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PdfToolBloc>().state;
    final info = widget.info;
    if (!info.isEncrypted) {
      return ListView(
        children: [
          _ChosenDocument(info: info),
          const _Hint('This PDF has no password. There is nothing to unlock.'),
        ],
      );
    }
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              _ChosenDocument(info: info),
              const _Hint(
                'Enter the password to save a copy that opens without it. '
                'Only unlock PDFs you are allowed to.',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: TextField(
                  controller: _password,
                  enabled: !state.busy,
                  obscureText: _hidden,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    labelText: 'PDF password',
                    errorText: state.inputError,
                    suffixIcon: IconButton(
                      tooltip: _hidden ? 'Show password' : 'Hide password',
                      onPressed: () => setState(() => _hidden = !_hidden),
                      icon: Icon(
                        _hidden
                            ? Icons.visibility_rounded
                            : Icons.visibility_off_rounded,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        _ActionPanel(
          children: [
            FilledButton.icon(
              onPressed: state.busy ? null : _submit,
              icon: const Icon(Icons.lock_open_rounded),
              label: const Text('Save unlocked copy'),
            ),
          ],
        ),
      ],
    );
  }
}
