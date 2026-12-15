import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/extensions/date_format_extension.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../domain/viewer_models.dart';
import '../bloc/viewer_bloc.dart';
import 'file_fallback_view.dart';
import 'viewer_menu.dart';

/// PDF viewer: zoom, text search, page jump, thumbnails, bookmarks, resume,
/// share, print and password prompt. Expects a [ViewerBloc] above it.
class PdfDocumentView extends StatefulWidget {
  const PdfDocumentView({
    super.key,
    required this.document,
    required this.initialPage,
  });

  final ViewerDocument document;
  final int initialPage;

  @override
  State<PdfDocumentView> createState() => _PdfDocumentViewState();
}

class _PdfDocumentViewState extends State<PdfDocumentView> {
  final _controller = PdfViewerController();
  late final PdfTextSearcher _searcher = PdfTextSearcher(_controller)
    ..addListener(_onSearchChanged);
  final _searchField = TextEditingController();
  final _searchFocus = FocusNode();

  bool _ready = false;
  bool _searchOpen = false;

  /// True once the user unlocked the file with a password.
  bool _passwordProtected = false;
  int _passwordAttempts = 0;

  ViewerBloc get _bloc => context.read<ViewerBloc>();

  /// Built once per theme: new params on every page change would make the
  /// viewer re-layout.
  PdfViewerParams? _paramsCache;
  Color? _paramsBackground;

  PdfViewerParams get _params {
    final background = context.colors.surfaceContainerHighest;
    final cached = _paramsCache;
    if (cached != null && _paramsBackground == background) return cached;
    _paramsBackground = background;
    final doc = widget.document.document;
    return _paramsCache = PdfViewerParams(
      backgroundColor: background,
      onViewerReady: _onViewerReady,
      onPageChanged: _onPageChanged,
      pagePaintCallbacks: [_searcher.pageTextMatchPaintCallback],
      loadingBannerBuilder: (context, downloaded, total) =>
          const LoadingView(label: 'Opening PDF…'),
      errorBannerBuilder: (context, error, stackTrace, ref) {
        if (error is PdfPasswordException) {
          return ErrorStateView(
            title: 'Password required',
            message: 'This PDF is protected. Enter its password to open it.',
            onRetry: () {
              _passwordAttempts = 0;
              unawaited(ref.resolveListenable().load(forceReload: true));
            },
          );
        }
        return ColoredBox(
          color: context.colors.surface,
          child: FileFallbackView(
            document: doc,
            reason: FallbackReason.unreadable,
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _searcher
      ..removeListener(_onSearchChanged)
      ..dispose();
    _searchField.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  Future<String?> _askPassword() async {
    _passwordAttempts++;
    // The provider is called while the document loads; wait for a frame so
    // a dialog can be shown safely.
    await SchedulerBinding.instance.endOfFrame;
    if (!mounted) return null;
    final password = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PasswordDialog(
        fileName: widget.document.document.name,
        showError: _passwordAttempts > 1,
      ),
    );
    if (password != null) _passwordProtected = true;
    return password;
  }

  void _onViewerReady(PdfDocument document, PdfViewerController controller) {
    _bloc.add(ViewerPdfLoaded(document.pages.length));
    setState(() => _ready = true);
  }

  void _onPageChanged(int? page) {
    if (page != null) _bloc.add(ViewerPageChanged(page));
  }

  void _openSearch() {
    setState(() => _searchOpen = true);
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    _searcher.resetTextSearch();
    _searchField.clear();
    setState(() => _searchOpen = false);
  }

  void _search(String text) {
    final query = text.trim();
    if (query.isEmpty) {
      _searcher.resetTextSearch();
      return;
    }
    _searcher.startTextSearch(query, startPageNumber: _controller.pageNumber);
  }

  void _goToPage(int page) {
    if (!_controller.isReady) return;
    unawaited(_controller.goToPage(pageNumber: page));
  }

  Future<void> _showPageJump() async {
    final count = _controller.pageCount;
    final page = await showDialog<int>(
      context: context,
      builder: (_) => _PageJumpDialog(
        pageCount: count,
        currentPage: _bloc.state.currentPage,
      ),
    );
    if (page != null) _goToPage(page);
  }

  Future<void> _showThumbnails() async {
    final document = _controller.document;
    final page = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _ThumbnailSheet(
        document: document,
        currentPage: _bloc.state.currentPage,
      ),
    );
    if (page != null) _goToPage(page);
  }

  Future<void> _showBookmarks() async {
    final page = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (_) =>
          BlocProvider.value(value: _bloc, child: const _BookmarksSheet()),
    );
    if (page != null) _goToPage(page);
  }

  void _print() {
    if (_passwordProtected) {
      context.showMessage(
        'Password-protected PDFs cannot be printed from DocuSmart. '
        'Use "Open with another app" to print it.',
      );
      return;
    }
    _bloc.add(const ViewerPrintRequested());
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.document.document;
    final state = context.watch<ViewerBloc>().state;
    final page = state.currentPage;
    final bookmarked = state.isBookmarked(page);
    return Scaffold(
      appBar: _searchOpen
          ? _searchBar(context)
          : AppBar(
              title: Text(doc.name, overflow: TextOverflow.ellipsis),
              actions: [
                IconButton(
                  tooltip: 'Search',
                  onPressed: _ready ? _openSearch : null,
                  icon: const Icon(Icons.search_rounded),
                ),
                IconButton(
                  tooltip: bookmarked ? 'Remove bookmark' : 'Bookmark page',
                  onPressed: _ready
                      ? () => _bloc.add(ViewerBookmarkToggled(page))
                      : null,
                  icon: Icon(
                    bookmarked
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_outline_rounded,
                  ),
                ),
                ViewerMenuButton(
                  document: doc,
                  entries: [
                    ViewerMenuEntry(
                      icon: Icons.numbers_rounded,
                      label: 'Go to page',
                      enabled: _ready,
                      onSelected: _showPageJump,
                    ),
                    ViewerMenuEntry(
                      icon: Icons.grid_view_rounded,
                      label: 'Pages',
                      enabled: _ready,
                      onSelected: _showThumbnails,
                    ),
                    ViewerMenuEntry(
                      icon: Icons.bookmarks_outlined,
                      label: 'Bookmarks',
                      enabled: _ready,
                      onSelected: _showBookmarks,
                    ),
                    ViewerMenuEntry(
                      icon: Icons.print_outlined,
                      label: 'Print',
                      enabled: _ready && !state.printing,
                      onSelected: _print,
                    ),
                  ],
                ),
              ],
            ),
      body: Stack(
        children: [
          PdfViewer.file(
            widget.document.file.path,
            controller: _controller,
            initialPageNumber: widget.initialPage,
            passwordProvider: _askPassword,
            params: _params,
          ),
          if (_ready && state.pageCount != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: AppSpacing.lg,
              child: Center(
                child: _PageIndicator(
                  page: page,
                  pageCount: state.pageCount!,
                  onTap: _showPageJump,
                ),
              ),
            ),
          if (state.printing) const LinearProgressIndicator(),
        ],
      ),
    );
  }

  PreferredSizeWidget _searchBar(BuildContext context) {
    final matches = _searcher.matches.length;
    final index = _searcher.currentIndex;
    final String status;
    if (_searcher.isSearching && matches == 0) {
      status = 'Searching…';
    } else if (_searcher.pattern == null) {
      status = '';
    } else if (matches == 0) {
      status = 'No results';
    } else {
      status = '${(index ?? 0) + 1} of $matches';
    }
    return AppBar(
      leading: IconButton(
        tooltip: 'Close search',
        onPressed: _closeSearch,
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      title: TextField(
        controller: _searchField,
        focusNode: _searchFocus,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          hintText: 'Search in document',
          border: InputBorder.none,
        ),
        onSubmitted: _search,
      ),
      actions: [
        if (status.isNotEmpty)
          Center(child: Text(status, style: context.textTheme.labelMedium)),
        IconButton(
          tooltip: 'Previous result',
          onPressed: _searcher.hasMatches
              ? () => unawaited(_searcher.goToPrevMatch())
              : null,
          icon: const Icon(Icons.keyboard_arrow_up_rounded),
        ),
        IconButton(
          tooltip: 'Next result',
          onPressed: _searcher.hasMatches
              ? () => unawaited(_searcher.goToNextMatch())
              : null,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
        ),
      ],
    );
  }
}

class _PageIndicator extends StatelessWidget {
  const _PageIndicator({
    required this.page,
    required this.pageCount,
    required this.onTap,
  });

  final int page;
  final int pageCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.inverseSurface.withValues(alpha: 0.85),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          child: Text(
            '$page / $pageCount',
            style: context.textTheme.labelLarge?.copyWith(
              color: context.colors.onInverseSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.fileName, required this.showError});

  final String fileName;
  final bool showError;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _field = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _submit() {
    if (_field.text.isEmpty) return;
    Navigator.of(context).pop(_field.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Password required'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('"${widget.fileName}" is protected.'),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _field,
            autofocus: true,
            obscureText: _obscure,
            enableSuggestions: false,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Password',
              errorText: widget.showError ? 'Incorrect password' : null,
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Open')),
      ],
    );
  }
}

class _PageJumpDialog extends StatefulWidget {
  const _PageJumpDialog({required this.pageCount, required this.currentPage});

  final int pageCount;
  final int currentPage;

  @override
  State<_PageJumpDialog> createState() => _PageJumpDialogState();
}

class _PageJumpDialogState extends State<_PageJumpDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _field = TextEditingController(text: '${widget.currentPage}');

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).pop(int.parse(_field.text.trim()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Go to page'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _field,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textInputAction: TextInputAction.go,
          onFieldSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Page (1–${widget.pageCount})',
          ),
          validator: (value) {
            final page = int.tryParse(value?.trim() ?? '');
            if (page == null || page < 1 || page > widget.pageCount) {
              return 'Enter a number from 1 to ${widget.pageCount}';
            }
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Go')),
      ],
    );
  }
}

class _ThumbnailSheet extends StatelessWidget {
  const _ThumbnailSheet({required this.document, required this.currentPage});

  final PdfDocument document;
  final int currentPage;

  @override
  Widget build(BuildContext context) {
    final pageCount = document.pages.length;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: GridView.builder(
        padding: const EdgeInsets.all(AppSpacing.lg),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 140,
          childAspectRatio: 0.66,
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
        ),
        itemCount: pageCount,
        itemBuilder: (context, index) {
          final page = index + 1;
          final selected = page == currentPage;
          return InkWell(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: () => Navigator.of(context).pop(page),
            child: Column(
              children: [
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: selected
                            ? context.colors.primary
                            : context.colors.outlineVariant,
                        width: selected ? 2.5 : 1,
                      ),
                    ),
                    child: PdfPageView(
                      document: document,
                      pageNumber: page,
                      maximumDpi: 72,
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '$page',
                  style: context.textTheme.labelMedium?.copyWith(
                    color: selected ? context.colors.primary : null,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BookmarksSheet extends StatelessWidget {
  const _BookmarksSheet();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ViewerBloc>().state;
    final bookmarks = state.bookmarks;
    if (bookmarks.isEmpty) {
      return const SizedBox(
        height: 260,
        child: EmptyStateView(
          icon: Icons.bookmark_outline_rounded,
          title: 'No bookmarks yet',
          message: 'Tap the bookmark icon to save the page you are reading.',
        ),
      );
    }
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final bookmark in bookmarks)
            ListTile(
              leading: const Icon(Icons.bookmark_rounded),
              title: Text(bookmark.label ?? 'Page ${bookmark.pageNumber}'),
              subtitle: Text(
                'Added ${bookmark.createdAt.formatDateTime(context)}',
              ),
              selected: bookmark.pageNumber == state.currentPage,
              onTap: () => Navigator.of(context).pop(bookmark.pageNumber),
              trailing: IconButton(
                tooltip: 'Remove bookmark',
                onPressed: () => context.read<ViewerBloc>().add(
                  ViewerBookmarkToggled(bookmark.pageNumber),
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
        ],
      ),
    );
  }
}
