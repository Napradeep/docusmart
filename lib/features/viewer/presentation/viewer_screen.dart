import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/errors/app_failure.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/state_views.dart';
import '../domain/viewer_models.dart';
import 'bloc/text_viewer_bloc.dart';
import 'bloc/viewer_bloc.dart';
import 'widgets/file_fallback_view.dart';
import 'widgets/image_document_view.dart';
import 'widgets/pdf_document_view.dart';
import 'widgets/text_document_view.dart';
import 'widgets/viewer_menu.dart';

/// Creates the bloc that pages through a text file.
typedef TextViewerBlocFactory = TextViewerBloc Function(File file);

/// Opens one document in the viewer that fits its type. Expects a
/// [ViewerBloc] above it.
class ViewerScreen extends StatelessWidget {
  const ViewerScreen({super.key, required this.textViewerBloc});

  final TextViewerBlocFactory textViewerBloc;

  @override
  Widget build(BuildContext context) {
    return BlocListener<ViewerBloc, ViewerState>(
      listenWhen: (previous, current) =>
          current.message != null && current.message != previous.message,
      listener: (context, state) =>
          context.showMessage(state.message!, isError: true),
      child: BlocBuilder<ViewerBloc, ViewerState>(
        buildWhen: (previous, current) =>
            previous.status != current.status ||
            previous.document != current.document,
        builder: (context, state) {
          final document = state.document;
          return switch (state.status) {
            ViewerStatus.loading => Scaffold(
              appBar: AppBar(),
              body: const LoadingView(label: 'Opening…'),
            ),
            ViewerStatus.failure => _FailureView(failure: state.failure),
            ViewerStatus.ready => switch (document!.kind) {
              ViewerKind.pdf => PdfDocumentView(
                document: document,
                initialPage: state.initialPage,
              ),
              ViewerKind.image => ImageDocumentView(document: document),
              ViewerKind.text => BlocProvider(
                create: (_) =>
                    textViewerBloc(document.file)
                      ..add(const TextViewerStarted()),
                child: TextDocumentView(document: document),
              ),
              ViewerKind.external => Scaffold(
                appBar: AppBar(
                  title: Text(
                    document.document.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                  actions: [ViewerMenuButton(document: document.document)],
                ),
                body: FileFallbackView(
                  document: document.document,
                  reason: FallbackReason.unsupported,
                ),
              ),
            },
          };
        },
      ),
    );
  }
}

class _FailureView extends StatelessWidget {
  const _FailureView({required this.failure});

  final AppFailure? failure;

  @override
  Widget build(BuildContext context) {
    final failure = this.failure;
    final (title, canRetry) = switch (failure) {
      MissingFileFailure() => ('File missing', false),
      NotFoundFailure() => ('File not available', false),
      _ => ('Could not open file', true),
    };
    return Scaffold(
      appBar: AppBar(),
      body: ErrorStateView(
        title: title,
        message: failure?.message ?? 'The file could not be opened.',
        onRetry: canRetry
            ? () => context.read<ViewerBloc>().add(const ViewerStarted())
            : null,
      ),
    );
  }
}
