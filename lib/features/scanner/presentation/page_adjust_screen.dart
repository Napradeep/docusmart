import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../domain/page_edit.dart';
import '../domain/page_models.dart';
import 'bloc/page_editor_bloc.dart';
import 'widgets/edited_page_image.dart';

/// Opens the adjust screen for [page]. The [PageEditorBloc] from [context]
/// receives the result.
Future<void> showPageAdjustScreen(BuildContext context, EditablePage page) {
  final bloc = context.read<PageEditorBloc>();
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => BlocProvider.value(
        value: bloc,
        child: PageAdjustScreen(page: page),
      ),
    ),
  );
}

/// Filter, brightness, contrast and rotation for one page, with a live
/// preview. Changes apply only when the user taps Done or Apply to all.
class PageAdjustScreen extends StatefulWidget {
  const PageAdjustScreen({super.key, required this.page});

  final EditablePage page;

  @override
  State<PageAdjustScreen> createState() => _PageAdjustScreenState();
}

class _PageAdjustScreenState extends State<PageAdjustScreen> {
  late PageEdit _edit = widget.page.edit;

  void _set(PageEdit edit) => setState(() => _edit = edit);

  void _done() {
    context.read<PageEditorBloc>().add(EditorPageEdited(widget.page.id, _edit));
    Navigator.of(context).pop();
  }

  void _applyToAll() {
    final bloc = context.read<PageEditorBloc>()
      ..add(EditorPageEdited(widget.page.id, _edit))
      ..add(EditorEditAppliedToAll(_edit));
    assert(!bloc.isClosed);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final pageCount = context.select<PageEditorBloc, int>(
      (b) => b.state.pages.length,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Adjust page'),
        actions: [
          TextButton(
            onPressed: _edit.hasColorChanges
                ? () => _set(PageEdit(quarterTurns: _edit.quarterTurns))
                : null,
            child: const Text('Reset'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ColoredBox(
                color: context.colors.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: EditedPageImage(
                      path: widget.page.path,
                      edit: _edit,
                      decodeWidth: 1400,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                0,
              ),
              child: Column(
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final filter in PageFilter.values)
                          Padding(
                            padding: const EdgeInsets.only(
                              right: AppSpacing.sm,
                            ),
                            child: ChoiceChip(
                              label: Text(filter.label),
                              selected: _edit.filter == filter,
                              onSelected: (_) =>
                                  _set(_edit.copyWith(filter: filter)),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _SliderRow(
                    icon: Icons.brightness_6_outlined,
                    label: 'Brightness',
                    value: _edit.brightness,
                    onChanged: (v) => _set(_edit.copyWith(brightness: v)),
                  ),
                  _SliderRow(
                    icon: Icons.contrast_rounded,
                    label: 'Contrast',
                    value: _edit.contrast,
                    onChanged: (v) => _set(_edit.copyWith(contrast: v)),
                  ),
                  Row(
                    children: [
                      IconButton.outlined(
                        tooltip: 'Rotate right',
                        onPressed: () => _set(_edit.rotatedClockwise()),
                        icon: const Icon(Icons.rotate_right_rounded),
                      ),
                      const Spacer(),
                      if (pageCount > 1) ...[
                        OutlinedButton(
                          onPressed: _applyToAll,
                          child: const Text('Apply to all'),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                      ],
                      FilledButton(onPressed: _done, child: const Text('Done')),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final percent = (value * 100).round();
    return Row(
      children: [
        Tooltip(message: label, child: Icon(icon, size: 20)),
        Expanded(
          child: Slider(
            value: value,
            min: -1,
            divisions: 40,
            label: '$label ${percent > 0 ? '+' : ''}$percent',
            semanticFormatterCallback: (v) => '$label ${(v * 100).round()}',
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '${percent > 0 ? '+' : ''}$percent',
            textAlign: TextAlign.end,
            style: context.textTheme.labelMedium,
          ),
        ),
      ],
    );
  }
}
