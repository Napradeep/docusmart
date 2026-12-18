import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../bloc/text_viewer_bloc.dart';

/// Selectable, chunked text-file content with an automatic load-more footer.
class TextDocumentContent extends StatelessWidget {
  const TextDocumentContent({
    super.key,
    required this.state,
    required this.monospace,
  });

  final TextViewerState state;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final baseStyle = context.textTheme.bodyMedium;
    final textStyle = monospace
        ? baseStyle?.copyWith(
            fontFamily: 'monospace',
            fontFamilyFallback: const ['Menlo', 'Courier New', 'Courier'],
            fontSize: 13,
          )
        : baseStyle;
    final lines = state.lines;
    return Scrollbar(
      child: SelectionArea(
        child: ListView.builder(
          padding: const EdgeInsets.all(AppSpacing.lg),
          itemCount: lines.length + (state.hasMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index < lines.length) {
              // Empty Text has no height, so keep blank source lines visible.
              return Text(
                lines[index].isEmpty ? ' ' : lines[index],
                style: textStyle,
              );
            }
            return const TextDocumentLoadMoreFooter();
          },
        ),
      ),
    );
  }
}

/// Requests the next text chunk after the current list has been laid out.
class TextDocumentLoadMoreFooter extends StatefulWidget {
  const TextDocumentLoadMoreFooter({super.key});

  @override
  State<TextDocumentLoadMoreFooter> createState() =>
      _TextDocumentLoadMoreFooterState();
}

class _TextDocumentLoadMoreFooterState
    extends State<TextDocumentLoadMoreFooter> {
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
