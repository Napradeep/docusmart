import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../domain/viewer_models.dart';
import '../bloc/text_viewer_bloc.dart';
import 'file_fallback_view.dart';
import 'viewer_menu.dart';

/// Shows TXT, MD, JSON, XML, LOG and CSV files, loading them in chunks as
/// the reader scrolls. Expects a [TextViewerBloc] above it.
class TextDocumentView extends StatelessWidget {
  const TextDocumentView({super.key, required this.document});

  final ViewerDocument document;

  /// Structured formats read better in a fixed-width font.
  static const Set<String> monospaceExtensions = {'json', 'xml', 'csv', 'log'};

  @override
  Widget build(BuildContext context) {
    final doc = document.document;
    return Scaffold(
      appBar: AppBar(
        title: Text(doc.name, overflow: TextOverflow.ellipsis),
        actions: [ViewerMenuButton(document: doc)],
      ),
      body: BlocBuilder<TextViewerBloc, TextViewerState>(
        builder: (context, state) => switch (state.status) {
          TextViewerStatus.loading => const LoadingView(label: 'Opening…'),
          TextViewerStatus.notText => FileFallbackView(
            document: doc,
            reason: FallbackReason.notText,
          ),
          TextViewerStatus.failure => FileFallbackView(
            document: doc,
            reason: FallbackReason.unreadable,
          ),
          TextViewerStatus.ready when state.lines.isEmpty && !state.hasMore =>
            const EmptyStateView(
              icon: Icons.notes_rounded,
              title: 'This file is empty',
            ),
          TextViewerStatus.ready => _TextLines(
            state: state,
            monospace: monospaceExtensions.contains(
              doc.extension.toLowerCase(),
            ),
          ),
        },
      ),
    );
  }
}

class _TextLines extends StatelessWidget {
  const _TextLines({required this.state, required this.monospace});

  final TextViewerState state;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final base = context.textTheme.bodyMedium;
    final style = monospace
        ? base?.copyWith(
            fontFamily: 'monospace',
            fontFamilyFallback: const ['Menlo', 'Courier New', 'Courier'],
            fontSize: 13,
          )
        : base;
    final lines = state.lines;
    return Scrollbar(
      child: SelectionArea(
        child: ListView.builder(
          padding: const EdgeInsets.all(AppSpacing.lg),
          itemCount: lines.length + (state.hasMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index < lines.length) {
              // An empty Text has no height, so blank lines keep a space.
              return Text(
                lines[index].isEmpty ? ' ' : lines[index],
                style: style,
              );
            }
            return const _LoadMoreFooter();
          },
        ),
      ),
    );
  }
}

/// Built when the reader nears the end of what is loaded; asks for the
/// next chunk. Repeated requests are dropped by the bloc.
class _LoadMoreFooter extends StatefulWidget {
  const _LoadMoreFooter();

  @override
  State<_LoadMoreFooter> createState() => _LoadMoreFooterState();
}

class _LoadMoreFooterState extends State<_LoadMoreFooter> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<TextViewerBloc>().add(const TextViewerMoreRequested());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(AppSpacing.lg),
      child: Center(
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      ),
    );
  }
}
