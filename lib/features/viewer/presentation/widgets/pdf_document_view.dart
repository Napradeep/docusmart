import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../domain/viewer_models.dart';
import '../bloc/viewer_bloc.dart';
import 'file_fallback_view.dart';
import 'pdf_bookmarks_sheet.dart';
import 'pdf_page_indicator.dart';
import 'pdf_page_jump_dialog.dart';
import 'pdf_password_dialog.dart';
import 'pdf_thumbnail_sheet.dart';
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
      builder: (_) => PdfPasswordDialog(
        fileName: widget.document.document.name,
        showError: _passwordAttempts > 1,
      ),
    );
    if (password != null) _passwordProtected = true;
    return password;
  }

  void _onViewerReady(PdfDocument document, PdfViewerController controller) {
    if (!mounted) return;
    _bloc.add(ViewerPdfLoaded(document.pages.length));
    setState(() => _ready = true);
  }

  void _onPageChanged(int? page) {
    if (mounted && page != null) _bloc.add(ViewerPageChanged(page));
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
      builder: (_) => PdfPageJumpDialog(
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
      builder: (_) => PdfThumbnailSheet(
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
          BlocProvider.value(value: _bloc, child: const PdfBookmarksSheet()),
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
                child: PdfPageIndicator(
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
