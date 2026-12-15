part of 'pdf_tool_screen.dart';

// ------------------------------------------------------------- Edit PDF

enum _EditKind { text, picture, cover }

/// An item being placed on a page. Positions and sizes are fractions of
/// the page as it is shown.
class _EditItem {
  _EditItem.text({
    required this.pageIndex,
    required this.text,
    required this.textColor,
    required this.bold,
    required this.aspect,
  }) : kind = _EditKind.text,
       picture = null,
       coverColor = CoverColor.white;

  _EditItem.picture({
    required this.pageIndex,
    required EditPicture this.picture,
    required this.aspect,
  }) : kind = _EditKind.picture,
       text = '',
       textColor = EditTextColor.black,
       bold = false,
       coverColor = CoverColor.white;

  _EditItem.cover({required this.pageIndex})
    : kind = _EditKind.cover,
      aspect = 0,
      picture = null,
      text = '',
      textColor = EditTextColor.black,
      bold = false,
      coverColor = CoverColor.white;

  final _EditKind kind;
  final int pageIndex;
  final EditPicture? picture;

  double left = 0.3;
  double top = 0.4;
  double width = 0.4;
  double height = 0.06;

  /// Height / width of the content in pixels, for text and pictures,
  /// which keep their shape.
  double aspect;

  String text;
  EditTextColor textColor;
  bool bold;
  CoverColor coverColor;

  bool get keepsShape => kind != _EditKind.cover;

  /// Sets [height] from [width] for items that keep their shape, then
  /// keeps the box on a page of [size].
  void fit(Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    if (keepsShape) {
      height = width * size.width * aspect / size.height;
      if (height > 1) {
        width /= height;
        height = 1;
      }
    }
    width = width.clamp(0.03, 1.0);
    height = height.clamp(0.01, 1.0);
    left = left.clamp(0.0, 1 - width);
    top = top.clamp(0.0, 1 - height);
  }

  PdfEdit toEdit() {
    final placement = PagePlacement(
      pageIndex: pageIndex,
      left: left,
      top: top,
      width: width,
      height: height,
    );
    return switch (kind) {
      _EditKind.text => TextEdit(
        placement,
        text: text,
        color: textColor,
        bold: bold,
      ),
      _EditKind.picture => PictureEdit(
        placement,
        documentId: picture!.documentId,
      ),
      _EditKind.cover => CoverEdit(placement, color: coverColor),
    };
  }
}

/// Text style shared by the on-screen preview and the size calculation.
/// The saved picture uses the same font settings (see
/// FlutterOverlayRenderer.text).
TextStyle _editTextStyle(double size, EditTextColor color, bool bold) =>
    TextStyle(
      inherit: false,
      fontSize: size,
      color: Color(color.argb),
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      fontFamilyFallback: const ['NotoSansTamil'],
    );

/// Width and height of [text] with [TextEdit.padding] around it, at a
/// font size of [size] pixels.
Size _measureEditText(String text, bool bold, double size) {
  final painter = TextPainter(
    text: TextSpan(
      text: text.trim(),
      style: _editTextStyle(size, EditTextColor.black, bold),
    ),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
  )..layout();
  final pad = size * TextEdit.padding * 2;
  final measured = Size(painter.width + pad, painter.height + pad);
  painter.dispose();
  return measured;
}

/// Height / width of the picture at [path], or null if it cannot be read.
Future<double?> _pictureAspect(String path) {
  final completer = Completer<double?>();
  final stream = ResizeImage(
    FileImage(File(path)),
    width: 400,
  ).resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      final image = info.image;
      if (!completer.isCompleted) {
        completer.complete(image.width > 0 ? image.height / image.width : null);
      }
      info.dispose();
      stream.removeListener(listener);
    },
    onError: (_, _) {
      if (!completer.isCompleted) completer.complete(null);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return completer.future;
}

class _EditOptionsView extends StatefulWidget {
  const _EditOptionsView({required this.info});

  final PdfInfo info;

  @override
  State<_EditOptionsView> createState() => _EditOptionsViewState();
}

class _EditOptionsViewState extends State<_EditOptionsView> {
  final List<_EditItem> _items = [];
  _EditItem? _selected;
  int _pageIndex = 0;

  /// Size of the page preview last shown.
  Size? _previewSize;

  /// Font size of new text, as a share of the page height (about 12 pt
  /// on an A4 page).
  static const _newTextSize = 0.017;

  @override
  void initState() {
    super.initState();
    context.read<PdfToolBloc>().add(const PdfToolPicturesRequested());
  }

  bool get _full => _items.length >= PdfEdit.maxItems;

  Size get _size => _previewSize ?? const Size(210, 297);

  void _add(_EditItem item) {
    final size = _size;
    item
      ..left = (1 - item.width) / 2
      ..top = 0.4;
    item.fit(size);
    setState(() {
      _items.add(item);
      _selected = item;
    });
  }

  Future<void> _addText() async {
    final entry = await _showEditTextDialog(context);
    if (entry == null || !mounted) return;
    final size = _size;
    final measured = _measureEditText(entry.text, entry.bold, 100);
    final item = _EditItem.text(
      pageIndex: _pageIndex,
      text: entry.text,
      textColor: entry.color,
      bold: entry.bold,
      aspect: measured.height / measured.width,
    );
    // Width that gives the default font size on this page.
    item.width = math.min(
      0.9,
      measured.width / 100 * _newTextSize * size.height / size.width,
    );
    _add(item);
  }

  Future<void> _changeText(_EditItem item) async {
    final entry = await _showEditTextDialog(
      context,
      text: item.text,
      color: item.textColor,
      bold: item.bold,
    );
    if (entry == null || !mounted) return;
    final before = _measureEditText(item.text, item.bold, 100);
    final after = _measureEditText(entry.text, entry.bold, 100);
    setState(() {
      // Keep the font size: the box grows or shrinks with the text.
      item
        ..text = entry.text
        ..textColor = entry.color
        ..bold = entry.bold
        ..aspect = after.height / after.width
        ..width = item.width * after.width / before.width;
      item.fit(_size);
    });
  }

  Future<void> _addPicture() async {
    final bloc = context.read<PdfToolBloc>();
    final picture = await showModalBottomSheet<EditPicture>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) =>
          BlocProvider.value(value: bloc, child: const _PictureSheet()),
    );
    if (picture == null || !mounted) return;
    final aspect = await _pictureAspect(picture.path);
    if (!mounted) return;
    if (aspect == null) {
      context.showMessage('This picture could not be read.', isError: true);
      return;
    }
    _add(
      _EditItem.picture(pageIndex: _pageIndex, picture: picture, aspect: aspect)
        ..width = 0.4,
    );
  }

  void _addCover() {
    _add(
      _EditItem.cover(pageIndex: _pageIndex)
        ..width = 0.4
        ..height = 0.05,
    );
  }

  void _delete(_EditItem item) {
    setState(() {
      _items.remove(item);
      if (_selected == item) _selected = null;
    });
  }

  void _goToPage(int index) {
    setState(() {
      _pageIndex = index;
      _selected = null;
    });
  }

  void _save(BuildContext context) {
    context.read<PdfToolBloc>().add(
      PdfToolEditRequested([for (final item in _items) item.toEdit()]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.select<PdfToolBloc, bool>((b) => b.state.busy);
    final info = widget.info;
    if (info.pageCount == 0) {
      return ListView(
        children: [
          _ChosenDocument(info: info),
          const _NeedsUnlock(),
        ],
      );
    }
    final count = info.pageCount;
    final selected = _selected;
    final hasCover = _items.any((i) => i.kind == _EditKind.cover);
    return Column(
      children: [
        _ChosenDocument(info: info),
        _Hint(
          _items.isEmpty
              ? 'Add text, a picture or a cover box, then drag it into place.'
              : _full
              ? 'You can add up to ${PdfEdit.maxItems} items at a time.'
              : 'Drag to move. Drag the round handle to resize. Tap an item '
                    'to change it.',
        ),
        if (count > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous page',
                onPressed: busy || _pageIndex == 0
                    ? null
                    : () => _goToPage(_pageIndex - 1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text(
                'Page ${_pageIndex + 1} of $count',
                style: context.textTheme.titleSmall,
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: busy || _pageIndex >= count - 1
                    ? null
                    : () => _goToPage(_pageIndex + 1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: LayoutBuilder(
              builder: (context, constraints) => _PagePreview(
                key: ValueKey('edit-page-$_pageIndex'),
                path: info.path,
                pageIndex: _pageIndex,
                maxHeight: constraints.maxHeight,
                overlay: (context, size) {
                  _previewSize = size;
                  final onPage = [
                    for (final item in _items)
                      if (item.pageIndex == _pageIndex) item..fit(size),
                  ];
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: () => setState(() => _selected = null),
                        ),
                      ),
                      for (final item in onPage)
                        _placedItem(context, item, size, busy),
                      if (selected != null && onPage.contains(selected))
                        _resizeHandle(context, selected, size, busy),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        if (selected != null)
          _SelectedItemBar(
            item: selected,
            busy: busy,
            onEditText: () => _changeText(selected),
            onCoverColor: (color) =>
                setState(() => selected.coverColor = color),
            onDelete: () => _delete(selected),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: busy || _full ? null : _addText,
                  icon: const Icon(Icons.title_rounded),
                  label: const _OneLine('Text'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: busy || _full ? null : _addPicture,
                  icon: const Icon(Icons.image_outlined),
                  label: const _OneLine('Picture'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: busy || _full ? null : _addCover,
                  icon: const Icon(Icons.rectangle_outlined),
                  label: const _OneLine('Cover'),
                ),
              ),
            ],
          ),
        ),
        if (hasCover)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: context.palette.amber,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'A cover box hides what is under it on the page, but '
                    'hidden text stays in the file and can still be copied '
                    'or searched. Do not use it to remove private details.',
                    style: context.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        _ActionPanel(
          children: [
            Builder(
              builder: (context) => FilledButton.icon(
                onPressed: busy || _items.isEmpty ? null : () => _save(context),
                icon: const Icon(Icons.save_alt_rounded),
                label: const Text('Save edited copy'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _placedItem(
    BuildContext context,
    _EditItem item,
    Size size,
    bool busy,
  ) {
    final isSelected = item == _selected;
    final content = switch (item.kind) {
      _EditKind.text => FittedBox(
        fit: BoxFit.contain,
        child: Padding(
          padding: const EdgeInsets.all(100 * TextEdit.padding),
          child: Text(
            item.text.trim(),
            style: _editTextStyle(100, item.textColor, item.bold),
            textScaler: TextScaler.noScaling,
          ),
        ),
      ),
      _EditKind.picture => Image.file(
        File(item.picture!.path),
        fit: BoxFit.contain,
        cacheWidth: 800,
        errorBuilder: (context, error, stackTrace) =>
            const Center(child: Icon(Icons.broken_image_outlined)),
      ),
      _EditKind.cover => ColoredBox(color: Color(item.coverColor.argb)),
    };
    final label = switch (item.kind) {
      _EditKind.text => 'Text: ${item.text.trim()}',
      _EditKind.picture => 'Picture: ${item.picture!.name}',
      _EditKind.cover => '${item.coverColor.label} cover box',
    };
    return Positioned(
      left: item.left * size.width,
      top: item.top * size.height,
      width: item.width * size.width,
      height: item.height * size.height,
      child: Semantics(
        label: label,
        selected: isSelected,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: busy ? null : () => setState(() => _selected = item),
          onPanStart: busy ? null : (_) => setState(() => _selected = item),
          onPanUpdate: busy
              ? null
              : (d) => setState(() {
                  item
                    ..left += d.delta.dx / size.width
                    ..top += d.delta.dy / size.height;
                  item.fit(size);
                }),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: isSelected
                  ? Border.all(color: context.colors.primary, width: 1.5)
                  : item.kind == _EditKind.cover &&
                        item.coverColor == CoverColor.white
                  ? Border.all(color: context.colors.outlineVariant)
                  : null,
            ),
            child: content,
          ),
        ),
      ),
    );
  }

  Widget _resizeHandle(
    BuildContext context,
    _EditItem item,
    Size size,
    bool busy,
  ) {
    const handle = 32.0;
    final right = (item.left + item.width) * size.width;
    final bottom = (item.top + item.height) * size.height;
    return Positioned(
      left: right - handle / 2,
      top: bottom - handle / 2,
      width: handle,
      height: handle,
      child: Semantics(
        label: 'Resize',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: busy
              ? null
              : (d) => setState(() {
                  item.width += d.delta.dx / size.width;
                  if (!item.keepsShape) {
                    item.height += d.delta.dy / size.height;
                  }
                  item.fit(size);
                }),
          child: Center(
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: context.colors.primary,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Actions for the selected item.
class _SelectedItemBar extends StatelessWidget {
  const _SelectedItemBar({
    required this.item,
    required this.busy,
    required this.onEditText,
    required this.onCoverColor,
    required this.onDelete,
  });

  final _EditItem item;
  final bool busy;
  final VoidCallback onEditText;
  final ValueChanged<CoverColor> onCoverColor;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        0,
      ),
      child: Row(
        children: [
          if (item.kind == _EditKind.text)
            TextButton.icon(
              onPressed: busy ? null : onEditText,
              icon: const Icon(Icons.edit_rounded),
              label: const Text('Edit text'),
            ),
          if (item.kind == _EditKind.cover)
            SegmentedButton<CoverColor>(
              showSelectedIcon: false,
              segments: [
                for (final color in CoverColor.values)
                  ButtonSegment(value: color, label: _OneLine(color.label)),
              ],
              selected: {item.coverColor},
              onSelectionChanged: busy ? null : (v) => onCoverColor(v.first),
            ),
          const Spacer(),
          TextButton.icon(
            onPressed: busy ? null : onDelete,
            style: TextButton.styleFrom(foregroundColor: context.colors.error),
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Remove'),
          ),
        ],
      ),
    );
  }
}

/// What the text dialog returns.
typedef _TextEntry = ({String text, EditTextColor color, bool bold});

Future<_TextEntry?> _showEditTextDialog(
  BuildContext context, {
  String text = '',
  EditTextColor color = EditTextColor.black,
  bool bold = false,
}) => showDialog<_TextEntry>(
  context: context,
  builder: (_) => _EditTextDialog(text: text, color: color, bold: bold),
);

class _EditTextDialog extends StatefulWidget {
  const _EditTextDialog({
    required this.text,
    required this.color,
    required this.bold,
  });

  final String text;
  final EditTextColor color;
  final bool bold;

  @override
  State<_EditTextDialog> createState() => _EditTextDialogState();
}

class _EditTextDialogState extends State<_EditTextDialog> {
  late final _controller = TextEditingController(text: widget.text);
  late EditTextColor _color = widget.color;
  late bool _bold = widget.bold;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _done() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).pop((text: text, color: _color, bold: _bold));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.text.isNotEmpty;
    return AlertDialog(
      title: Text(editing ? 'Edit text' : 'Add text'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              maxLength: TextEdit.maxLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Text',
                hintText: 'Any language',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<EditTextColor>(
              showSelectedIcon: false,
              segments: [
                for (final color in EditTextColor.values)
                  ButtonSegment(
                    value: color,
                    label: _OneLine(color.label),
                    icon: Icon(Icons.circle, color: Color(color.argb)),
                  ),
              ],
              selected: {_color},
              onSelectionChanged: (v) => setState(() => _color = v.first),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Bold'),
              value: _bold,
              onChanged: (v) => setState(() => _bold = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _controller.text.trim().isEmpty ? null : _done,
          child: Text(editing ? 'Done' : 'Add'),
        ),
      ],
    );
  }
}

/// Pictures in the library to choose from.
class _PictureSheet extends StatelessWidget {
  const _PictureSheet();

  @override
  Widget build(BuildContext context) {
    final pictures = context.select<PdfToolBloc, List<EditPicture>?>(
      (b) => b.state.pictures,
    );
    final height = MediaQuery.sizeOf(context).height * 0.6;
    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Text(
              'Choose a picture',
              style: context.textTheme.titleMedium,
            ),
          ),
          Expanded(
            child: switch (pictures) {
              null => const Center(child: CircularProgressIndicator()),
              [] => Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Text(
                  'No pictures in your library yet. Import a photo or a '
                  'logo in Files first, then come back.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
              ),
              final list => GridView.builder(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 130,
                  mainAxisSpacing: AppSpacing.sm,
                  crossAxisSpacing: AppSpacing.sm,
                ),
                itemCount: list.length,
                itemBuilder: (context, index) {
                  final picture = list[index];
                  return Semantics(
                    label: picture.name,
                    button: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      onTap: () => Navigator.of(context).pop(picture),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        child: ColoredBox(
                          color: context.colors.surfaceContainerHighest,
                          child: Image.file(
                            File(picture.path),
                            fit: BoxFit.contain,
                            cacheWidth: 260,
                            excludeFromSemantics: true,
                            errorBuilder: (context, error, stackTrace) =>
                                const Center(
                                  child: Icon(Icons.broken_image_outlined),
                                ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            },
          ),
        ],
      ),
    );
  }
}

/// A button label that shrinks to fit a narrow screen instead of breaking
/// a word across two lines.
class _OneLine extends StatelessWidget {
  const _OneLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, softWrap: false),
  );
}
