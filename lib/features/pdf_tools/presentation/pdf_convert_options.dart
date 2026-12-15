part of 'pdf_tool_screen.dart';

// ------------------------------------------------------------- Compress

class _CompressOptionsView extends StatefulWidget {
  const _CompressOptionsView({required this.info});

  final PdfInfo info;

  @override
  State<_CompressOptionsView> createState() => _CompressOptionsViewState();
}

class _CompressOptionsViewState extends State<_CompressOptionsView> {
  CompressionLevel _level = CompressionLevel.balanced;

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
    final size = state.documentById(info.documentId)?.sizeBytes;
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              _ChosenDocument(info: info),
              if (size != null) _Hint('Now ${size.toReadableSize()}.'),
              const _SectionLabel('How small'),
              RadioGroup<CompressionLevel>(
                groupValue: _level,
                onChanged: (v) {
                  if (busy || v == null) return;
                  setState(() => _level = v);
                },
                child: Column(
                  children: [
                    for (final level in CompressionLevel.values)
                      RadioListTile<CompressionLevel>(
                        value: level,
                        enabled: !busy,
                        title: Text(level.label),
                        subtitle: Text(level.description),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  0,
                ),
                child: Card(
                  color: context.palette.tint(
                    context.palette.amber,
                    context.theme.brightness,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          color: context.palette.amber,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        const Expanded(
                          child: Text(
                            'Pages are saved as pictures, so text in the '
                            'copy cannot be selected or searched. Links and '
                            'form fields are removed. The original stays as '
                            'it is.',
                          ),
                        ),
                      ],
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
              onPressed: busy
                  ? null
                  : () => context.read<PdfToolBloc>().add(
                      PdfToolCompressRequested(_level),
                    ),
              icon: const Icon(Icons.compress_rounded),
              label: const Text('Compress PDF'),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------- PDF to Word

class _ToWordOptionsView extends StatelessWidget {
  const _ToWordOptionsView({required this.info});

  final PdfInfo info;

  @override
  Widget build(BuildContext context) {
    final busy = context.select<PdfToolBloc, bool>((b) => b.state.busy);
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
              const _Hint(
                'Saves the text of every page as a Word (.docx) file you can '
                'edit. Lines and pages are kept; layout, tables, pictures '
                'and fonts are not.',
              ),
              const _Hint(
                'For a scanned PDF, run Text recognition (OCR) on it first, '
                'so there is text to convert.',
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
                      const PdfToolToWordRequested(),
                    ),
              icon: const Icon(Icons.description_rounded),
              label: const Text('Save as Word (.docx)'),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------- Word to PDF

class _FromWordBody extends StatelessWidget {
  const _FromWordBody();

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<PdfToolBloc>();
    final state = context.watch<PdfToolBloc>().state;
    final selected = state.selectedIds.isEmpty
        ? null
        : state.selectedIds.single;
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              const _Hint(
                'Choose a Word (.docx) or text (.txt) file. Its text is '
                'saved as a PDF; layout, tables and pictures are not kept.',
              ),
              for (final doc in state.documents)
                DocumentListTile(
                  key: ValueKey('word-${doc.id}'),
                  document: doc,
                  selected: doc.id == selected,
                  onTap: state.busy
                      ? () {}
                      : () {
                          // One file at a time: swap the choice.
                          if (selected != null) {
                            bloc.add(PdfToolDocumentToggled(selected));
                          }
                          if (selected != doc.id) {
                            bloc.add(PdfToolDocumentToggled(doc.id));
                          }
                        },
                ),
            ],
          ),
        ),
        _ActionPanel(
          children: [
            FilledButton.icon(
              onPressed: state.busy || selected == null
                  ? null
                  : () => bloc.add(const PdfToolFromWordRequested()),
              icon: const Icon(Icons.picture_as_pdf_rounded),
              label: Text(
                selected == null ? 'Choose a file' : 'Convert to PDF',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// --------------------------------------------------------- PDF to Excel

class _ToExcelView extends StatefulWidget {
  const _ToExcelView({required this.info});

  final PdfInfo info;

  @override
  State<_ToExcelView> createState() => _ToExcelViewState();
}

class _ToExcelViewState extends State<_ToExcelView> {
  bool _oneSheet = false;
  int _shown = 0;

  /// Rows shown in the preview; the file has all of them.
  static const _previewRows = 40;

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final busy = context.select<PdfToolBloc, bool>((b) => b.state.busy);
    final tables = context.select<PdfToolBloc, List<PageTable>?>(
      (b) => b.state.tables,
    );
    if (info.pageCount == 0) {
      return ListView(
        children: [
          _ChosenDocument(info: info),
          const _NeedsUnlock(),
        ],
      );
    }
    final pages = [
      for (final t in tables ?? const <PageTable>[])
        if (!t.isEmpty) t,
    ];
    final shown = pages.isEmpty
        ? null
        : pages[_shown.clamp(0, pages.length - 1)];
    final rowCount = pages.fold(0, (sum, t) => sum + t.rows.length);
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              _ChosenDocument(info: info),
              if (tables == null) ...[
                const _Hint(
                  'Finds the rows and columns of tables in the PDF and saves '
                  'them as an Excel (.xlsx) file. Amounts become numbers you '
                  'can add up. Works best with PDFs made by a computer, such '
                  'as bank statements and invoices.',
                ),
                const _Hint(
                  'For a scanned PDF, run Text recognition (OCR) first. '
                  'Columns of scanned pages are only split at wide spaces.',
                ),
              ] else if (shown != null) ...[
                _Hint(
                  '$rowCount ${rowCount == 1 ? 'row' : 'rows'} on '
                  '${pages.length} ${pages.length == 1 ? 'page' : 'pages'}. '
                  'Check the preview, then save.',
                ),
                if (pages.length > 1)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Previous page',
                        onPressed: _shown == 0
                            ? null
                            : () => setState(() => _shown--),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text(
                        'Page ${shown.pageNumber}',
                        style: context.textTheme.titleSmall,
                      ),
                      IconButton(
                        tooltip: 'Next page',
                        onPressed: _shown >= pages.length - 1
                            ? null
                            : () => setState(() => _shown++),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                if (!shown.hasColumns || shown.fromRecognisedText)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.sm,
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
                            shown.fromRecognisedText
                                ? 'This page is scanned, so columns are '
                                      'only split where the recognised text '
                                      'has wide spaces.'
                                : 'No columns were found on this page, so '
                                      'each line goes in one cell.',
                            style: context.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                _TablePreview(table: shown, maxRows: _previewRows),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.lg,
                    0,
                  ),
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: false,
                        label: Text('Sheet per page'),
                      ),
                      ButtonSegment(value: true, label: Text('One sheet')),
                    ],
                    selected: {_oneSheet},
                    onSelectionChanged: busy
                        ? null
                        : (v) => setState(() => _oneSheet = v.first),
                  ),
                ),
              ],
            ],
          ),
        ),
        _ActionPanel(
          children: [
            if (tables == null)
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () => context.read<PdfToolBloc>().add(
                        const PdfToolTablesRequested(),
                      ),
                icon: const Icon(Icons.table_chart_rounded),
                label: const Text('Find tables'),
              )
            else
              FilledButton.icon(
                onPressed: busy || pages.isEmpty
                    ? null
                    : () => context.read<PdfToolBloc>().add(
                        PdfToolExcelSaveRequested(oneSheet: _oneSheet),
                      ),
                icon: const Icon(Icons.save_alt_rounded),
                label: const Text('Save as Excel (.xlsx)'),
              ),
          ],
        ),
      ],
    );
  }
}

/// The first rows of a page table, scrolling sideways when wide.
class _TablePreview extends StatelessWidget {
  const _TablePreview({required this.table, required this.maxRows});

  final PageTable table;
  final int maxRows;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rows = table.rows.take(maxRows).toList();
    final columns = math.max(1, table.columnCount);
    final border = BorderSide(color: colors.outlineVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder(
              top: border,
              bottom: border,
              left: border,
              right: border,
              horizontalInside: border,
              verticalInside: border,
            ),
            children: [
              TableRow(
                decoration: BoxDecoration(color: colors.surfaceContainerHigh),
                children: [
                  for (var c = 0; c < columns; c++)
                    _cell(context, TableExtractor.columnName(c), header: true),
                ],
              ),
              for (final row in rows)
                TableRow(
                  children: [
                    for (var c = 0; c < columns; c++)
                      _cell(context, c < row.length ? row[c] : ''),
                  ],
                ),
            ],
          ),
        ),
        if (table.rows.length > maxRows)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              0,
            ),
            child: Text(
              '${table.rows.length - maxRows} more rows on this page are '
              'saved too.',
              style: context.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Widget _cell(BuildContext context, String text, {bool header = false}) {
    final number = !header && TableExtractor.numberIn(text) != null;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, maxWidth: 200),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: number ? TextAlign.right : TextAlign.left,
          style: header
              ? context.textTheme.labelSmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                )
              : context.textTheme.bodySmall,
        ),
      ),
    );
  }
}
