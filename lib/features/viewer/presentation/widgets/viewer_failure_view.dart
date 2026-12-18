import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../shared/widgets/state_views.dart';
import '../bloc/viewer_bloc.dart';

/// Displays a recoverable or permanent error while opening a document.
class ViewerFailureView extends StatelessWidget {
  const ViewerFailureView({super.key, required this.failure});

  final AppFailure? failure;

  @override
  Widget build(BuildContext context) {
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
