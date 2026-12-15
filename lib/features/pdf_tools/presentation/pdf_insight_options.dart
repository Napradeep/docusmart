part of 'pdf_tool_screen.dart';

/// Opens the PDF at [pageNumber].
void _openPage(BuildContext context, int documentId, int pageNumber) =>
    context.push(AppRoutes.viewer(documentId, page: pageNumber));

/// A small "Page N" button that opens the PDF there.
class _PageLink extends StatelessWidget {
  const _PageLink({required this.documentId, required this.pageNumber});

  final int documentId;
  final int pageNumber;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: const Icon(Icons.open_in_new_rounded, size: 16),
      label: Text('Page $pageNumber'),
      visualDensity: VisualDensity.compact,
      onPressed: () => _openPage(context, documentId, pageNumber),
    );
  }
}

/// Explains that nothing leaves the phone and nothing is made up.
class _OfflineNote extends StatelessWidget {
  const _OfflineNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        0,
      ),
      child: Card(
        color: palette.tint(palette.green, context.theme.brightness),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.offline_bolt_rounded, color: palette.green),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: Text(text)),
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------- Key points

class _KeyPointsView extends StatelessWidget {
  const _KeyPointsView({required this.info});

  final PdfInfo info;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PdfToolBloc>().state;
    final bloc = context.read<PdfToolBloc>();
    if (info.pageCount == 0) {
      return ListView(
        children: [
          _ChosenDocument(info: info),
          const _NeedsUnlock(),
        ],
      );
    }
    final points = state.keyPoints;
    final found = points != null && points.points.isNotEmpty;
    final base = info.name.replaceAll(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              _ChosenDocument(info: info),
              if (!found) ...[
                const _OfflineNote(
                  'Key points picks the sentences that carry the most '
                  'meaning, using the words of the PDF itself. It runs on '
                  'your phone, uploads nothing and never writes new text.',
                ),
                const _Hint('Scanned PDFs need Text recognition (OCR) first.'),
              ] else ...[
                const _SectionLabel('Key points'),
                for (final point in points.points)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.xs,
                    ),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.md,
                          AppSpacing.md,
                          AppSpacing.xs,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SelectableText(
                              point.text,
                              style: context.textTheme.bodyLarge,
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: _PageLink(
                                documentId: info.documentId,
                                pageNumber: point.pageNumber,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (points.keywords.isNotEmpty) ...[
                  const _SectionLabel('Key words'),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final word in points.keywords)
                          Chip(label: Text(word)),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
              ],
            ],
          ),
        ),
        _ActionPanel(
          children: [
            if (!found)
              FilledButton.icon(
                onPressed: state.busy
                    ? null
                    : () => bloc.add(const PdfToolKeyPointsRequested()),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('Find key points'),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: points.asText(base)),
                        );
                        if (context.mounted) context.showMessage('Copied.');
                      },
                      icon: const Icon(Icons.copy_rounded),
                      label: const Text('Copy'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: state.busy
                          ? null
                          : () => bloc.add(
                              PdfToolTextSaveRequested(
                                '$base - key points',
                                points.asText(base),
                              ),
                            ),
                      icon: const Icon(Icons.save_alt_rounded),
                      label: const Text('Save as text'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------- Ask the PDF

class _AskView extends StatefulWidget {
  const _AskView({required this.info});

  final PdfInfo info;

  @override
  State<_AskView> createState() => _AskViewState();
}

class _AskViewState extends State<_AskView> {
  final _question = TextEditingController();
  final _scroll = ScrollController();
  final _latestAnswer = GlobalKey();

  @override
  void dispose() {
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls so the newest question is at the top. The list builds items
  /// lazily, so first jump to the end (which builds it), then align it.
  void _revealLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _latestAnswer.currentContext;
        if (!mounted || target == null) return;
        Scrollable.ensureVisible(
          target,
          duration: AppMotion.medium,
          curve: AppMotion.enter,
        );
      });
    });
  }

  void _ask(BuildContext context) {
    final text = _question.text;
    if (text.trim().isEmpty) return;
    context.read<PdfToolBloc>().add(PdfToolQuestionAsked(text));
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    if (info.pageCount == 0) {
      return ListView(
        children: [
          _ChosenDocument(info: info),
          const _NeedsUnlock(),
        ],
      );
    }
    final state = context.watch<PdfToolBloc>().state;
    return BlocListener<PdfToolBloc, PdfToolState>(
      listenWhen: (a, b) => b.answers.length > a.answers.length,
      listener: (context, state) {
        _question.clear();
        _revealLatest();
      },
      child: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              children: [
                _ChosenDocument(info: info),
                if (state.answers.isEmpty) ...[
                  const _OfflineNote(
                    'Ask in your own words, for example "When is the payment '
                    'due?". DocuSmart shows the passages of the PDF that use '
                    'the same words. It runs on your phone, uploads nothing '
                    'and never makes up an answer.',
                  ),
                  const _Hint(
                    'Scanned PDFs need Text recognition (OCR) first.',
                  ),
                ],
                for (final (i, answer) in state.answers.indexed)
                  _AnswerView(
                    key: i == state.answers.length - 1 ? _latestAnswer : null,
                    documentId: info.documentId,
                    answer: answer,
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              // The same bottom space as the other bottom bars, so the box
              // stays clear of the gesture bar on edge-to-edge Android.
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.sm,
                AppSpacing.lg,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _question,
                      enabled: !state.busy,
                      // A plain-text keyboard: with more than one line
                      // Flutter would pick a multiline one, whose Enter key
                      // adds a line on Android instead of asking.
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.search,
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: 'Ask about this PDF',
                        errorText: state.inputError,
                      ),
                      onSubmitted: (_) => _ask(context),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  IconButton.filled(
                    tooltip: 'Ask',
                    onPressed: state.busy ? null : () => _ask(context),
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnswerView extends StatelessWidget {
  const _AnswerView({
    super.key,
    required this.documentId,
    required this.answer,
  });

  final int documentId;
  final PdfAnswer answer;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return FadeSlideIn(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: AppSpacing.lg),
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 320),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Text(
                  answer.question,
                  style: TextStyle(color: colors.onPrimaryContainer),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (answer.matches.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    'No passage in this PDF uses those words. Try other '
                    'words, or a shorter question.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              )
            else ...[
              if (answer.matches.first.isPartial)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                    'No passage uses all of your words, so these may not '
                    'answer it. Try words the PDF itself might use.',
                    style: context.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final (i, match) in answer.matches.indexed)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.xs,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          match.isPartial
                              ? 'PARTLY MATCHES'
                              : i == 0
                              ? 'BEST MATCH'
                              : 'ALSO MENTIONED',
                          style: context.textTheme.labelSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        SelectableText.rich(
                          _highlight(context, match),
                          style: context.textTheme.bodyMedium,
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: _PageLink(
                            documentId: documentId,
                            pageNumber: match.snippet.pageNumber,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// The passage with the question's words in bold.
  TextSpan _highlight(BuildContext context, PassageMatch match) {
    final text = match.snippet.text;
    final words = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
    final spans = <TextSpan>[];
    var last = 0;
    final strong = TextStyle(
      fontWeight: FontWeight.w700,
      backgroundColor: context.palette.tint(
        context.palette.amber,
        context.theme.brightness,
      ),
    );
    for (final m in words.allMatches(text)) {
      if (!PassageIndex.wordMatches(m[0]!, match.matchedWords)) continue;
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      spans.add(TextSpan(text: m[0], style: strong));
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(children: spans);
  }
}
