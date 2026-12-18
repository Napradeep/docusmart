import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../shared/widgets/state_views.dart';
import '../../domain/viewer_models.dart';
import '../bloc/text_viewer_bloc.dart';
import 'file_fallback_view.dart';
import 'text_document_content.dart';
import 'viewer_menu.dart';

/// Shows supported text files, loading content incrementally as it scrolls.
class TextDocumentView extends StatelessWidget {
  const TextDocumentView({super.key, required this.document});

  final ViewerDocument document;

  /// Structured formats read better in a fixed-width font.
  static const Set<String> monospaceExtensions = {'json', 'xml', 'csv', 'log'};

  @override
  Widget build(BuildContext context) {
    final documentDetails = document.document;
    return Scaffold(
      appBar: AppBar(
        title: Text(documentDetails.name, overflow: TextOverflow.ellipsis),
        actions: [ViewerMenuButton(document: documentDetails)],
      ),
      body: BlocBuilder<TextViewerBloc, TextViewerState>(
        builder: (context, state) => switch (state.status) {
          TextViewerStatus.loading => const LoadingView(label: 'Opening…'),
          TextViewerStatus.notText => FileFallbackView(
            document: documentDetails,
            reason: FallbackReason.notText,
          ),
          TextViewerStatus.failure => FileFallbackView(
            document: documentDetails,
            reason: FallbackReason.unreadable,
          ),
          TextViewerStatus.ready when state.lines.isEmpty && !state.hasMore =>
            const EmptyStateView(
              icon: Icons.notes_rounded,
              title: 'This file is empty',
            ),
          TextViewerStatus.ready => TextDocumentContent(
            state: state,
            monospace: monospaceExtensions.contains(
              documentDetails.extension.toLowerCase(),
            ),
          ),
        },
      ),
    );
  }
}
