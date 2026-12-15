import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../files/presentation/folder_picker_screen.dart';
import '../../domain/page_models.dart';

/// The user's choices in [showSavePagesDialog].
final class SavePagesOptions {
  const SavePagesOptions({
    required this.name,
    required this.format,
    required this.folderId,
  });

  final String name;
  final SaveFormat format;
  final int? folderId;
}

/// Default name such as "Scan 2026-12-13 14.05".
String defaultPageSetName(PageWorkflow workflow, DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp =
      '${now.year}-${two(now.month)}-${two(now.day)} '
      '${two(now.hour)}.${two(now.minute)}';
  return '${workflow == PageWorkflow.scan ? 'Scan' : 'PDF'} $stamp';
}

/// Asks for a name, format (scans only) and folder. Returns null if the
/// user cancelled.
Future<SavePagesOptions?> showSavePagesDialog(
  BuildContext context, {
  required PageWorkflow workflow,
  required int pageCount,
}) => showDialog<SavePagesOptions>(
  context: context,
  builder: (_) => _SavePagesDialog(workflow: workflow, pageCount: pageCount),
);

class _SavePagesDialog extends StatefulWidget {
  const _SavePagesDialog({required this.workflow, required this.pageCount});

  final PageWorkflow workflow;
  final int pageCount;

  @override
  State<_SavePagesDialog> createState() => _SavePagesDialogState();
}

class _SavePagesDialogState extends State<_SavePagesDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: defaultPageSetName(widget.workflow, DateTime.now()),
  );
  SaveFormat _format = SaveFormat.pdf;
  FolderChoice _folder = const FolderChoice(null);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _changeFolder() async {
    final choice = await pickFolder(
      context,
      FolderPickerRequest(
        title: 'Save to',
        actionLabel: 'Save here',
        initialFolderId: _folder.folderId,
      ),
    );
    if (choice != null && mounted) setState(() => _folder = choice);
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(
      SavePagesOptions(
        name: _name.text.trim(),
        format: _format,
        folderId: _folder.folderId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.pageCount == 1
        ? '1 page'
        : '${widget.pageCount} pages';
    return AlertDialog(
      title: Text(
        widget.workflow == PageWorkflow.scan ? 'Save scan' : 'Save PDF',
      ),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _name,
              autofocus: true,
              maxLength: 80,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(labelText: 'Name'),
              onFieldSubmitted: (_) => _submit(),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? 'Enter a name'
                  : null,
            ),
            if (widget.workflow == PageWorkflow.scan) ...[
              const SizedBox(height: AppSpacing.sm),
              SegmentedButton<SaveFormat>(
                segments: const [
                  ButtonSegment(
                    value: SaveFormat.pdf,
                    label: Text('PDF'),
                    icon: Icon(Icons.picture_as_pdf_outlined),
                  ),
                  ButtonSegment(
                    value: SaveFormat.images,
                    label: Text('Images'),
                    icon: Icon(Icons.image_outlined),
                  ),
                ],
                selected: {_format},
                onSelectionChanged: (s) => setState(() => _format = s.first),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                _format == SaveFormat.pdf
                    ? 'One PDF with $pages.'
                    : widget.pageCount == 1
                    ? 'One JPG image.'
                    : '${widget.pageCount} JPG images, one per page.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Save to'),
              subtitle: Text(_folder.label),
              trailing: TextButton(
                onPressed: _changeFolder,
                child: const Text('Change'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
