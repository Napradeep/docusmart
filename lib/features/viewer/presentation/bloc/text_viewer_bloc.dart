import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/services/app_logger.dart';
import '../../data/text_file_reader.dart';

sealed class TextViewerEvent extends Equatable {
  const TextViewerEvent();

  @override
  List<Object?> get props => [];
}

final class TextViewerStarted extends TextViewerEvent {
  const TextViewerStarted();
}

/// The user scrolled near the end of the loaded text.
final class TextViewerMoreRequested extends TextViewerEvent {
  const TextViewerMoreRequested();
}

enum TextViewerStatus { loading, ready, notText, failure }

final class TextViewerState extends Equatable {
  const TextViewerState({
    this.status = TextViewerStatus.loading,
    this.lines = const [],
    this.hasMore = false,
    this.loadingMore = false,
  });

  final TextViewerStatus status;
  final List<String> lines;
  final bool hasMore;
  final bool loadingMore;

  @override
  List<Object?> get props => [status, lines, hasMore, loadingMore];
}

/// Pages through a text file chunk by chunk.
class TextViewerBloc extends Bloc<TextViewerEvent, TextViewerState> {
  TextViewerBloc({required this._reader, required this._logger})
    : super(const TextViewerState()) {
    on<TextViewerStarted>(_onStarted, transformer: droppable());
    on<TextViewerMoreRequested>(_onMore, transformer: droppable());
  }

  final TextFileReader _reader;
  final AppLogger _logger;

  /// Enough lines to fill the first screens even when lines are short.
  static const int minLinesPerLoad = 300;

  Future<void> _onStarted(
    TextViewerStarted event,
    Emitter<TextViewerState> emit,
  ) async {
    await _load(emit, const []);
  }

  Future<void> _onMore(
    TextViewerMoreRequested event,
    Emitter<TextViewerState> emit,
  ) async {
    if (!state.hasMore || state.status != TextViewerStatus.ready) return;
    emit(
      TextViewerState(
        status: state.status,
        lines: state.lines,
        hasMore: true,
        loadingMore: true,
      ),
    );
    await _load(emit, state.lines);
  }

  Future<void> _load(
    Emitter<TextViewerState> emit,
    List<String> existing,
  ) async {
    final lines = [...existing];
    var isLast = false;
    try {
      final target = existing.length + minLinesPerLoad;
      while (!isLast && lines.length < target) {
        final chunk = await _reader.readNext();
        lines.addAll(chunk.lines);
        isLast = chunk.isLast;
      }
      emit(
        TextViewerState(
          status: TextViewerStatus.ready,
          lines: lines,
          hasMore: !isLast,
        ),
      );
    } on NotTextException {
      emit(const TextViewerState(status: TextViewerStatus.notText));
    } on Object catch (error) {
      _logger.warning('Text file could not be read', error: error);
      emit(
        existing.isEmpty
            ? const TextViewerState(status: TextViewerStatus.failure)
            : TextViewerState(status: TextViewerStatus.ready, lines: existing),
      );
    }
  }

  @override
  Future<void> close() async {
    await _reader.close();
    return super.close();
  }
}
