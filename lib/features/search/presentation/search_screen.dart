import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/models/document_enums.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/file_type_visuals.dart';
import '../../../shared/widgets/library_tiles.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/search_models.dart';
import 'bloc/search_bloc.dart';

/// Global search over names, folders, types and recognised text.
/// Expects a [SearchBloc] above it.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  SearchBloc get _bloc => context.read<SearchBloc>();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _useText(String text) {
    _controller
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
    _focus.unfocus();
    _bloc.add(SearchSubmitted(text));
  }

  void _clear() {
    _controller.clear();
    _bloc.add(const SearchTextChanged(''));
    _focus.requestFocus();
  }

  Future<void> _open(String location) async {
    _bloc.add(const SearchResultOpened());
    _focus.unfocus();
    await context.push(location);
    // The document may have been renamed, starred or deleted meanwhile.
    if (mounted) _bloc.add(const SearchRefreshed());
  }

  Future<void> _clearRecent() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Clear recent searches?',
      message: 'Your search history on this device will be removed.',
      confirmLabel: 'Clear',
      destructive: true,
    );
    if (confirmed && mounted) _bloc.add(const SearchRecentCleared());
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SearchBloc, SearchState>(
      builder: (context, state) {
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: TextField(
              controller: _controller,
              focusNode: _focus,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Search documents and text',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
              ),
              onChanged: (text) => _bloc.add(SearchTextChanged(text)),
              onSubmitted: (text) => _bloc.add(SearchSubmitted(text)),
            ),
            actions: [
              if (state.hasText)
                IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _clear,
                ),
              PopupMenuButton<SearchSort>(
                tooltip: 'Sort',
                icon: const Icon(Icons.sort_rounded),
                initialValue: state.query.sort,
                onSelected: (sort) => _bloc.add(SearchSortChanged(sort)),
                itemBuilder: (_) => [
                  for (final sort in SearchSort.values)
                    CheckedPopupMenuItem(
                      value: sort,
                      checked: sort == state.query.sort,
                      child: Text(sort.label),
                    ),
                ],
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(52),
              child: Column(
                children: [
                  _FilterBar(query: state.query),
                  SizedBox(
                    height: 4,
                    child: state.status == SearchStatus.searching
                        ? const LinearProgressIndicator()
                        : null,
                  ),
                ],
              ),
            ),
          ),
          body: !state.hasText
              ? _RecentView(
                  recent: state.recent,
                  onSelected: _useText,
                  onRemoved: (text) => _bloc.add(SearchRecentRemoved(text)),
                  onClear: _clearRecent,
                )
              : _ResultsView(
                  state: state,
                  onSuggestion: _useText,
                  onOpenDocument: (hit) => _open(
                    AppRoutes.viewer(hit.document.id, page: hit.pageNumber),
                  ),
                  onOpenFolder: (id) {
                    _bloc.add(const SearchResultOpened());
                    context.go(AppRoutes.folder(id));
                  },
                ),
        );
      },
    );
  }
}

/// Filters shown in the chip row, in order.
const List<DocumentFileType> _filterTypes = [
  DocumentFileType.pdf,
  DocumentFileType.image,
  DocumentFileType.word,
  DocumentFileType.excel,
  DocumentFileType.powerPoint,
  DocumentFileType.text,
  DocumentFileType.audio,
  DocumentFileType.video,
  DocumentFileType.archive,
  DocumentFileType.other,
];

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.query});

  final SearchQuery query;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<SearchBloc>();
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        children: [
          FilterChip(
            avatar: const Icon(Icons.star_outline_rounded, size: 18),
            label: const Text('Starred'),
            selected: query.starredOnly,
            onSelected: (_) => bloc.add(const SearchStarredToggled()),
          ),
          for (final type in _filterTypes) ...[
            const SizedBox(width: AppSpacing.sm),
            FilterChip(
              label: Text(type.label),
              selected: query.fileType == type,
              onSelected: (selected) =>
                  bloc.add(SearchFileTypeChanged(selected ? type : null)),
            ),
          ],
        ],
      ),
    );
  }
}

class _RecentView extends StatelessWidget {
  const _RecentView({
    required this.recent,
    required this.onSelected,
    required this.onRemoved,
    required this.onClear,
  });

  final List<String> recent;
  final ValueChanged<String> onSelected;
  final ValueChanged<String> onRemoved;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    if (recent.isEmpty) {
      return const EmptyStateView(
        icon: Icons.search_rounded,
        title: 'Search your documents',
        message:
            'Find files by name, folder, type or the text recognised in '
            'them.',
      );
    }
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.sm,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Recent searches',
                  style: context.textTheme.titleSmall,
                ),
              ),
              TextButton(onPressed: onClear, child: const Text('Clear')),
            ],
          ),
        ),
        for (final text in recent)
          ListTile(
            leading: const Icon(Icons.history_rounded),
            title: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => onRemoved(text),
            ),
            onTap: () => onSelected(text),
          ),
      ],
    );
  }
}

class _ResultsView extends StatelessWidget {
  const _ResultsView({
    required this.state,
    required this.onSuggestion,
    required this.onOpenDocument,
    required this.onOpenFolder,
  });

  final SearchState state;
  final ValueChanged<String> onSuggestion;
  final ValueChanged<DocumentHit> onOpenDocument;
  final ValueChanged<int> onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final suggestions = state.suggestions;
    final results = state.results;
    final query = state.query.text.trim();

    final Widget? statusView = switch (state.status) {
      SearchStatus.failure => ErrorStateView(
        message: state.failure?.message ?? 'Please try again.',
        onRetry: () => context.read<SearchBloc>().add(const SearchRefreshed()),
      ),
      SearchStatus.done when results.isEmpty => EmptyStateView(
        icon: Icons.search_off_rounded,
        title: 'No results',
        message: state.query.hasFilters
            ? 'Nothing matches "$query" with these filters.'
            : 'Nothing matches "$query". Text inside scans is searchable '
                  'after you recognise it.',
      ),
      _ => null,
    };

    return ListView(
      children: [
        for (final suggestion in suggestions)
          ListTile(
            leading: const Icon(Icons.history_rounded),
            title: HighlightedText(text: suggestion, query: query),
            onTap: () => onSuggestion(suggestion),
          ),
        if (suggestions.isNotEmpty) const Divider(),
        if (statusView != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxl),
            child: statusView,
          ),
        if (statusView == null && !results.isEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.xs,
            ),
            child: Text(
              results.count == 1 ? '1 result' : '${results.count} results',
              style: context.textTheme.labelLarge?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ),
          for (final folder in results.folders)
            FolderListTile(
              folder: folder,
              subtitle: 'Folder',
              onTap: () => onOpenFolder(folder.id),
            ),
          for (final hit in results.documents)
            _DocumentHitTile(
              hit: hit,
              query: query,
              onTap: () => onOpenDocument(hit),
            ),
        ],
      ],
    );
  }
}

class _DocumentHitTile extends StatelessWidget {
  const _DocumentHitTile({
    required this.hit,
    required this.query,
    required this.onTap,
  });

  final DocumentHit hit;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final snippet = hit.snippet;
    final muted = context.textTheme.bodyMedium?.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return ListTile(
      leading: FileTypeBadge(document: hit.document),
      title: HighlightedText(
        text: hit.document.name,
        query: query,
        style: context.textTheme.bodyLarge,
      ),
      subtitle: snippet == null
          ? Text(
              documentSubtitle(context, hit.document),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hit.pageNumber != null)
                  Text('Page ${hit.pageNumber}', style: muted),
                HighlightedText(
                  text: snippet,
                  query: query,
                  style: muted,
                  maxLines: 2,
                ),
              ],
            ),
      onTap: onTap,
    );
  }
}

/// [text] with every case-insensitive occurrence of [query] in bold, on a
/// tinted background.
class HighlightedText extends StatelessWidget {
  const HighlightedText({
    super.key,
    required this.text,
    required this.query,
    this.style,
    this.maxLines = 1,
  });

  final String text;
  final String query;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final base = style ?? DefaultTextStyle.of(context).style;
    final highlight = base.copyWith(
      fontWeight: FontWeight.w700,
      color: context.colors.onSurface,
      backgroundColor: context.colors.primaryContainer,
    );
    return Text.rich(
      TextSpan(children: highlightSpans(text, query, base, highlight)),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Splits [text] into spans, styling matches of [query] with [highlight].
List<TextSpan> highlightSpans(
  String text,
  String query,
  TextStyle base,
  TextStyle highlight,
) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return [TextSpan(text: text, style: base)];
  final lower = text.toLowerCase();
  // Lower-casing can change length for a few scripts; then skip
  // highlighting rather than mark the wrong letters.
  if (lower.length != text.length) return [TextSpan(text: text, style: base)];
  final spans = <TextSpan>[];
  var start = 0;
  while (true) {
    final index = lower.indexOf(needle, start);
    if (index < 0) break;
    if (index > start) {
      spans.add(TextSpan(text: text.substring(start, index), style: base));
    }
    spans.add(
      TextSpan(
        text: text.substring(index, index + needle.length),
        style: highlight,
      ),
    );
    start = index + needle.length;
  }
  if (start < text.length) {
    spans.add(TextSpan(text: text.substring(start), style: base));
  }
  return spans;
}
