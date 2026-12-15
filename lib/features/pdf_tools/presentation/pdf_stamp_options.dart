part of 'pdf_tool_screen.dart';

// ------------------------------------------------------- Page preview

/// A PDF file opened once for [builder], kept across rebuilds. pdfrx
/// compares document references by identity, so making a new one on
/// every rebuild (each step of a drag, each page moved) would close and
/// reload the PDF, interrupting gestures and flashing the pages.
class _FileDocumentBuilder extends StatefulWidget {
  const _FileDocumentBuilder({required this.path, required this.builder});

  final String path;
  final PdfDocumentViewBuilderFunction builder;

  @override
  State<_FileDocumentBuilder> createState() => _FileDocumentBuilderState();
}

class _FileDocumentBuilderState extends State<_FileDocumentBuilder> {
  late PdfDocumentRef _ref = PdfDocumentRefFile(widget.path);

  @override
  void didUpdateWidget(covariant _FileDocumentBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _ref = PdfDocumentRefFile(widget.path);
  }

  @override
  Widget build(BuildContext context) =>
      PdfDocumentViewBuilder(documentRef: _ref, builder: widget.builder);
}

/// One page of the PDF, as it is shown (rotation applied), with
/// [overlay] drawn on top at the same size.
class _PagePreview extends StatelessWidget {
  const _PagePreview({
    super.key,
    required this.path,
    required this.pageIndex,
    required this.overlay,
    this.maxHeight = 340,
  });

  final String path;
  final int pageIndex;
  final double maxHeight;
  final Widget Function(BuildContext context, Size size) overlay;

  @override
  Widget build(BuildContext context) {
    return _FileDocumentBuilder(
      path: path,
      builder: (context, document) {
        final pages = document?.pages ?? const <PdfPage>[];
        final page = pageIndex < pages.length ? pages[pageIndex] : null;
        final aspect = page == null || page.height <= 0
            ? 210 / 297
            : page.width / page.height;
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: AspectRatio(
              aspectRatio: aspect,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: context.colors.outlineVariant),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = constraints.biggest;
                    return Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        if (document != null && page != null)
                          Positioned.fill(
                            child: PdfPageView(
                              document: document,
                              pageNumber: pageIndex + 1,
                              maximumDpi: 110,
                              backgroundColor: Colors.white,
                            ),
                          ),
                        Positioned.fill(child: overlay(context, size)),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------ Watermark

class _WatermarkOptionsView extends StatefulWidget {
  const _WatermarkOptionsView({required this.info});

  final PdfInfo info;

  @override
  State<_WatermarkOptionsView> createState() => _WatermarkOptionsViewState();
}

class _WatermarkOptionsViewState extends State<_WatermarkOptionsView> {
  static const _presets = ['CONFIDENTIAL', 'DRAFT', 'COPY', 'PAID', 'SAMPLE'];

  final _text = TextEditingController(text: 'CONFIDENTIAL');
  var _options = const WatermarkOptions();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _update(WatermarkOptions options) => setState(() => _options = options);

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PdfToolBloc>().state;
    final busy = state.busy;
    final info = widget.info;
    if (info.pageCount == 0) {
      return ListView(
        children: [
          _ChosenDocument(info: info),
          const _NeedsUnlock(),
        ],
      );
    }
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              _ChosenDocument(info: info),
              const SizedBox(height: AppSpacing.lg),
              _PagePreview(
                path: info.path,
                pageIndex: 0,
                maxHeight: 280,
                overlay: (context, size) =>
                    _WatermarkPreview(options: _options, size: size),
              ),
              const _SectionLabel('Text'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: TextField(
                  controller: _text,
                  enabled: !busy,
                  maxLength: WatermarkOptions.maxLength,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'Watermark text',
                    errorText: state.inputError,
                  ),
                  onChanged: (value) => _update(_options.copyWith(text: value)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final preset in _presets)
                      ActionChip(
                        label: Text(preset),
                        onPressed: busy
                            ? null
                            : () {
                                _text.text = preset;
                                _update(_options.copyWith(text: preset));
                              },
                      ),
                  ],
                ),
              ),
              const _SectionLabel('Colour'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: SegmentedButton<WatermarkColor>(
                  segments: [
                    for (final c in WatermarkColor.values)
                      ButtonSegment(
                        value: c,
                        label: Text(c.label),
                        icon: Icon(Icons.circle, color: Color(c.argb)),
                      ),
                  ],
                  selected: {_options.color},
                  onSelectionChanged: busy
                      ? null
                      : (v) => _update(_options.copyWith(color: v.first)),
                ),
              ),
              const _SectionLabel('Size and direction'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: SegmentedButton<WatermarkSize>(
                  segments: [
                    for (final s in WatermarkSize.values)
                      ButtonSegment(value: s, label: Text(s.label)),
                  ],
                  selected: {_options.size},
                  onSelectionChanged: busy
                      ? null
                      : (v) => _update(_options.copyWith(size: v.first)),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: true,
                      label: Text('Diagonal'),
                      icon: Icon(Icons.north_east_rounded),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('Straight'),
                      icon: Icon(Icons.east_rounded),
                    ),
                  ],
                  selected: {_options.diagonal},
                  onSelectionChanged: busy
                      ? null
                      : (v) => _update(_options.copyWith(diagonal: v.first)),
                ),
              ),
              _SectionLabel('Strength: ${(_options.opacity * 100).round()}%'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                child: Slider(
                  value: _options.opacity,
                  min: WatermarkOptions.minOpacity,
                  max: WatermarkOptions.maxOpacity,
                  divisions: 10,
                  label: '${(_options.opacity * 100).round()}%',
                  onChanged: busy
                      ? null
                      : (v) => _update(_options.copyWith(opacity: v)),
                ),
              ),
              const _Hint(
                'The watermark is added to every page of a copy. The '
                'original stays as it is.',
              ),
            ],
          ),
        ),
        _ActionPanel(
          children: [
            FilledButton.icon(
              onPressed: busy
                  ? null
                  : () => context.read<PdfToolBloc>().add(
                      PdfToolWatermarkRequested(_options),
                    ),
              icon: const Icon(Icons.branding_watermark_rounded),
              label: const Text('Save watermarked copy'),
            ),
          ],
        ),
      ],
    );
  }
}

/// An approximation of the saved watermark, drawn by Flutter.
class _WatermarkPreview extends StatelessWidget {
  const _WatermarkPreview({required this.options, required this.size});

  final WatermarkOptions options;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final text = options.text.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final w = size.width;
    final h = size.height;
    final angle = options.diagonal ? math.atan2(h, w) : 0.0;
    final cos = math.cos(angle);
    final sin = math.sin(angle);
    // Text height relative to its width, roughly, for bold capitals.
    final k = 1.3 / (0.72 * math.max(text.characters.length, 1));
    final boxW =
        options.size.pageFraction *
        math.min(w / (cos + k * sin), h / (sin + k * cos));
    return Center(
      child: Transform.rotate(
        angle: -angle,
        child: SizedBox(
          width: boxW,
          height: boxW * k,
          child: FittedBox(
            child: Text(
              text,
              maxLines: 1,
              style: TextStyle(
                color: Color(options.color.argb)
                    .withValues(alpha: options.opacity),
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------- Page numbers

class _PageNumberOptionsView extends StatefulWidget {
  const _PageNumberOptionsView({required this.info});

  final PdfInfo info;

  @override
  State<_PageNumberOptionsView> createState() => _PageNumberOptionsViewState();
}

class _PageNumberOptionsViewState extends State<_PageNumberOptionsView> {
  var _options = const PageNumberOptions();

  void _update(PageNumberOptions options) => setState(() => _options = options);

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
    final labels = _options.labels(info.pageCount);
    final previewIndex = _options.skipFirstPage && info.pageCount > 1 ? 1 : 0;
    final canSkip = info.pageCount > 1;
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              _ChosenDocument(info: info),
              const SizedBox(height: AppSpacing.lg),
              _PagePreview(
                path: info.path,
                pageIndex: previewIndex,
                maxHeight: 260,
                overlay: (context, size) => _PageNumberPreview(
                  label: labels[previewIndex] ?? '',
                  position: _options.position,
                  size: size,
                ),
              ),
              const _SectionLabel('Position'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final pos in PageNumberPosition.values)
                      ChoiceChip(
                        label: Text(pos.label),
                        selected: _options.position == pos,
                        onSelected: busy
                            ? null
                            : (_) => _update(_options.copyWith(position: pos)),
                      ),
                  ],
                ),
              ),
              const _SectionLabel('Style'),
              RadioGroup<PageNumberFormat>(
                groupValue: _options.format,
                onChanged: (v) {
                  if (busy || v == null) return;
                  _update(_options.copyWith(format: v));
                },
                child: Column(
                  children: [
                    for (final format in PageNumberFormat.values)
                      RadioListTile<PageNumberFormat>(
                        value: format,
                        enabled: !busy,
                        title: Text(format.example),
                      ),
                  ],
                ),
              ),
              const _SectionLabel('Numbering'),
              ListTile(
                title: const Text('First number'),
                subtitle: Text(
                  'The first numbered page shows '
                  '${_options.startAt}.',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Lower first number',
                      onPressed: busy || _options.startAt <= 1
                          ? null
                          : () => _update(
                              _options.copyWith(startAt: _options.startAt - 1),
                            ),
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${_options.startAt}',
                        textAlign: TextAlign.center,
                        style: context.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Raise first number',
                      onPressed:
                          busy || _options.startAt >= PageNumberOptions.maxStart
                          ? null
                          : () => _update(
                              _options.copyWith(startAt: _options.startAt + 1),
                            ),
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
              ),
              SwitchListTile(
                title: const Text('No number on the first page'),
                subtitle: const Text('For a cover page.'),
                value: _options.skipFirstPage && canSkip,
                onChanged: busy || !canSkip
                    ? null
                    : (v) => _update(_options.copyWith(skipFirstPage: v)),
              ),
              const _Hint(
                'Numbers are added to a copy. The original stays as it is.',
              ),
            ],
          ),
        ),
        _ActionPanel(
          children: [
            FilledButton.icon(
              onPressed: busy
                  ? null
                  : () => context.read<PdfToolBloc>().add(
                      PdfToolPageNumbersRequested(_options),
                    ),
              icon: const Icon(Icons.format_list_numbered_rounded),
              label: const Text('Add page numbers'),
            ),
          ],
        ),
      ],
    );
  }
}

class _PageNumberPreview extends StatelessWidget {
  const _PageNumberPreview({
    required this.label,
    required this.position,
    required this.size,
  });

  final String label;
  final PageNumberPosition position;
  final Size size;

  @override
  Widget build(BuildContext context) {
    // Same proportions as the saved PDF (see pdf_stamper.dart), with the
    // preview's width standing in for the page width in points.
    final minSide = math.min(size.width, size.height);
    final scale = size.width / 612;
    final fontSize = (minSide / 55).clamp(8.0 * scale, 14.0 * scale);
    final margin = (minSide * 0.045).clamp(14.0 * scale, 40.0 * scale);
    return Padding(
      padding: EdgeInsets.all(margin),
      child: Align(
        alignment: Alignment(position.align.toDouble(), position.top ? -1 : 1),
        child: Text(
          label,
          style: TextStyle(
            color: const Color(0xFF282828),
            fontSize: math.max(fontSize, 6),
            fontFamily: 'Helvetica',
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ Signature

/// Extra space the renderer adds around the strokes, in pad pixels.
const double _signaturePad = 3;

class _SignOptionsView extends StatefulWidget {
  const _SignOptionsView({required this.info});

  final PdfInfo info;

  @override
  State<_SignOptionsView> createState() => _SignOptionsViewState();
}

class _SignOptionsViewState extends State<_SignOptionsView> {
  final List<List<StrokePoint>> _strokes = [];
  SignatureInk _ink = SignatureInk.black;
  bool _placing = false;
  int _pageIndex = 0;

  /// Box position and width as fractions of the shown page.
  double _left = 0.55;
  double _top = 0.8;
  double _width = 0.35;

  /// Size of the page preview last shown.
  Size? _previewSize;

  Signature get _signature =>
      Signature([for (final stroke in _strokes) List.of(stroke)]);

  /// Height / width of the rendered signature image.
  double get _aspect {
    final b = _signature.bounds;
    if (b == null) return 0.4;
    return (b.height + _signaturePad * 2) / (b.width + _signaturePad * 2);
  }

  /// The box height as a fraction of the page, for a page of [size].
  double _heightFor(Size size) =>
      size.height <= 0 ? 0 : _width * size.width * _aspect / size.height;

  void _startPlacing() {
    setState(() {
      _placing = true;
      _pageIndex = widget.info.pageCount - 1;
      _width = 0.35;
      _left = 1 - _width - 0.06;
      _top = 0.78;
    });
  }

  /// Keeps the box on the page.
  void _clamp(Size size) {
    var h = _heightFor(size);
    if (h > 0.9) {
      _width *= 0.9 / h;
      h = 0.9;
    }
    _left = _left.clamp(0.0, 1 - _width);
    _top = _top.clamp(0.0, math.max(0.0, 1 - h));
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
    return AnimatedSwitcher(
      duration: AppMotion.medium,
      child: _placing ? _placeStep(context, busy) : _drawStep(context, busy),
    );
  }

  Widget _drawStep(BuildContext context, bool busy) {
    final empty = _signature.isEmpty;
    return Column(
      key: const ValueKey('draw'),
      children: [
        _ChosenDocument(info: widget.info),
        const _Hint('Sign with your finger in the box.'),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: _SignaturePad(
              strokes: _strokes,
              ink: Color(_ink.argb),
              enabled: !busy,
              onChanged: () => setState(() {}),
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
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<SignatureInk>(
                  segments: [
                    for (final ink in SignatureInk.values)
                      ButtonSegment(
                        value: ink,
                        label: Text(ink.label),
                        icon: Icon(Icons.circle, color: Color(ink.argb)),
                      ),
                  ],
                  selected: {_ink},
                  onSelectionChanged: (v) => setState(() => _ink = v.first),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              TextButton.icon(
                onPressed: empty ? null : () => setState(_strokes.clear),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Clear'),
              ),
            ],
          ),
        ),
        _ActionPanel(
          children: [
            FilledButton.icon(
              onPressed: empty || busy ? null : _startPlacing,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Next: place signature'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _placeStep(BuildContext context, bool busy) {
    final info = widget.info;
    final count = info.pageCount;
    final signature = _signature;
    return Column(
      key: const ValueKey('place'),
      children: [
        _ChosenDocument(info: info),
        const _Hint('Drag the signature to where it belongs.'),
        if (count > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous page',
                onPressed: busy || _pageIndex == 0
                    ? null
                    : () => setState(() => _pageIndex--),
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
                    : () => setState(() => _pageIndex++),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: LayoutBuilder(
              builder: (context, constraints) => _PagePreview(
                key: ValueKey('sign-page-$_pageIndex'),
                path: info.path,
                pageIndex: _pageIndex,
                maxHeight: constraints.maxHeight,
                overlay: (context, size) {
                  _previewSize = size;
                  _clamp(size);
                  final h = _heightFor(size);
                  return Stack(
                    children: [
                      Positioned(
                        left: _left * size.width,
                        top: _top * size.height,
                        width: _width * size.width,
                        height: h * size.height,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: busy
                              ? null
                              : (d) => setState(() {
                                  _left += d.delta.dx / size.width;
                                  _top += d.delta.dy / size.height;
                                }),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: context.colors.primary,
                                width: 1.5,
                              ),
                              color: context.colors.primary.withValues(
                                alpha: 0.06,
                              ),
                            ),
                            child: CustomPaint(
                              painter: _SignaturePainter(
                                signature,
                                Color(_ink.argb),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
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
              const Icon(Icons.photo_size_select_small_rounded),
              Expanded(
                child: Slider(
                  value: _width,
                  min: 0.12,
                  max: 0.7,
                  label: 'Signature size',
                  onChanged: busy ? null : (v) => setState(() => _width = v),
                ),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        _placing = false;
                        _strokes.clear();
                      }),
                child: const Text('Redraw'),
              ),
            ],
          ),
        ),
        _ActionPanel(
          children: [
            Builder(
              builder: (context) => FilledButton.icon(
                onPressed: busy ? null : () => _save(context),
                icon: const Icon(Icons.draw_rounded),
                label: const Text('Save signed copy'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _save(BuildContext context) {
    // The preview has the page's shape, which sets the box height.
    final size = _previewSize ?? const Size(1, 1.414);
    _clamp(size);
    context.read<PdfToolBloc>().add(
      PdfToolSignRequested(
        _signature,
        _ink,
        PagePlacement(
          pageIndex: _pageIndex,
          left: _left,
          top: _top,
          width: _width,
          height: _heightFor(size),
        ),
      ),
    );
  }
}

/// A box to draw a signature in with a finger.
class _SignaturePad extends StatelessWidget {
  const _SignaturePad({
    required this.strokes,
    required this.ink,
    required this.enabled,
    required this.onChanged,
  });

  final List<List<StrokePoint>> strokes;
  final Color ink;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final empty = strokes.every((s) => s.isEmpty);
    return Semantics(
      label: 'Signature box. Draw your signature here.',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: context.colors.outlineVariant),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: enabled
                ? (d) {
                    strokes.add([
                      (x: d.localPosition.dx, y: d.localPosition.dy),
                    ]);
                    onChanged();
                  }
                : null,
            onPanUpdate: enabled
                ? (d) {
                    if (strokes.isEmpty) return;
                    strokes.last.add((
                      x: d.localPosition.dx,
                      y: d.localPosition.dy,
                    ));
                    onChanged();
                  }
                : null,
            child: Stack(
              children: [
                Positioned(
                  left: AppSpacing.xl,
                  right: AppSpacing.xl,
                  bottom: 48,
                  child: Container(
                    height: 1,
                    color: Colors.black.withValues(alpha: 0.25),
                  ),
                ),
                if (empty)
                  const Positioned(
                    left: AppSpacing.xl,
                    bottom: 56,
                    child: Text(
                      'Sign here',
                      style: TextStyle(color: Colors.black45),
                    ),
                  ),
                Positioned.fill(
                  child: CustomPaint(
                    painter: _StrokesPainter(strokes, ink, strokes.length),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints strokes as drawn, in pad coordinates.
class _StrokesPainter extends CustomPainter {
  _StrokesPainter(this.strokes, this.ink, this.count)
    : points = strokes.fold(0, (n, s) => n + s.length);

  final List<List<StrokePoint>> strokes;
  final Color ink;
  final int count;
  final int points;

  @override
  void paint(Canvas canvas, Size size) {
    _paintStrokes(canvas, strokes, ink, 3, (pt) => Offset(pt.x, pt.y));
  }

  @override
  bool shouldRepaint(_StrokesPainter old) =>
      old.points != points || old.count != count || old.ink != ink;
}

/// Paints a signature scaled into the box, as the renderer will.
class _SignaturePainter extends CustomPainter {
  const _SignaturePainter(this.signature, this.ink);

  final Signature signature;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final b = signature.bounds;
    if (b == null) return;
    final contentW = b.width + _signaturePad * 2;
    final scale = size.width / contentW;
    _paintStrokes(
      canvas,
      signature.strokes,
      ink,
      _signaturePad * scale,
      (pt) => Offset(
        (pt.x - b.left + _signaturePad) * scale,
        (pt.y - b.top + _signaturePad) * scale,
      ),
    );
  }

  @override
  bool shouldRepaint(_SignaturePainter old) =>
      old.signature != signature || old.ink != ink;
}

void _paintStrokes(
  Canvas canvas,
  List<List<StrokePoint>> strokes,
  Color ink,
  double width,
  Offset Function(StrokePoint) map,
) {
  final paint = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  for (final stroke in strokes) {
    if (stroke.isEmpty) continue;
    if (stroke.length == 1) {
      canvas.drawCircle(map(stroke.first), width / 2, Paint()..color = ink);
      continue;
    }
    final path = Path();
    final first = map(stroke.first);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < stroke.length - 1; i++) {
      final p = map(stroke[i]);
      final next = map(stroke[i + 1]);
      path.quadraticBezierTo(
        p.dx,
        p.dy,
        (p.dx + next.dx) / 2,
        (p.dy + next.dy) / 2,
      );
    }
    final last = map(stroke.last);
    path.lineTo(last.dx, last.dy);
    canvas.drawPath(path, paint);
  }
}
