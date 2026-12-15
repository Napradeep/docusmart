import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../shared/models/document_enums.dart';
import '../../domain/search_models.dart';
import '../../domain/search_repository.dart';

sealed class SearchEvent extends Equatable {
  const SearchEvent();

  @override
  List<Object?> get props => [];
}

/// Events that change the query. They share one restartable handler, so a
/// newer query always cancels an older search and results never arrive out
/// of order.
sealed class SearchQueryEvent extends SearchEvent {
  const SearchQueryEvent();
}

/// Loads recent searches.
final class SearchStarted extends SearchEvent {
  const SearchStarted();
}

final class SearchTextChanged extends SearchQueryEvent {
  const SearchTextChanged(this.text);

  final String text;

  @override
  List<Object?> get props => [text];
}

/// The user pressed search on the keyboard, or picked a recent search or a
/// suggestion; runs at once and remembers the text.
final class SearchSubmitted extends SearchQueryEvent {
  const SearchSubmitted(this.text);

  final String text;

  @override
  List<Object?> get props => [text];
}

final class SearchFileTypeChanged extends SearchQueryEvent {
  const SearchFileTypeChanged(this.fileType);

  final DocumentFileType? fileType;

  @override
  List<Object?> get props => [fileType];
}

final class SearchStarredToggled extends SearchQueryEvent {
  const SearchStarredToggled();
}

final class SearchSortChanged extends SearchQueryEvent {
  const SearchSortChanged(this.sort);

  final SearchSort sort;

  @override
  List<Object?> get props => [sort];
}

/// A result was opened; the current text becomes a recent search.
final class SearchResultOpened extends SearchEvent {
  const SearchResultOpened();
}

final class SearchRecentRemoved extends SearchEvent {
  const SearchRecentRemoved(this.text);

  final String text;

  @override
  List<Object?> get props => [text];
}

final class SearchRecentCleared extends SearchEvent {
  const SearchRecentCleared();
}

/// Re-runs the current search, for example after returning from a result.
final class SearchRefreshed extends SearchQueryEvent {
  const SearchRefreshed();
}

enum SearchStatus { idle, searching, done, failure }

final class SearchState extends Equatable {
  const SearchState({
    this.query = const SearchQuery(text: ''),
    this.status = SearchStatus.idle,
    this.results = const SearchResults(),
    this.recent = const [],
    this.failure,
  });

  final SearchQuery query;
  final SearchStatus status;
  final SearchResults results;
  final List<String> recent;
  final AppFailure? failure;

  bool get hasText => query.text.trim().isNotEmpty;

  /// Recent searches that contain the typed text (and are not equal to it).
  List<String> get suggestions {
    final text = query.text.trim().toLowerCase();
    if (text.isEmpty) return const [];
    return [
      for (final r in recent)
        if (r.toLowerCase().contains(text) && r.toLowerCase() != text) r,
    ].take(5).toList();
  }

  SearchState copyWith({
    SearchQuery? query,
    SearchStatus? status,
    SearchResults? results,
    List<String>? recent,
    AppFailure? Function()? failure,
  }) => SearchState(
    query: query ?? this.query,
    status: status ?? this.status,
    results: results ?? this.results,
    recent: recent ?? this.recent,
    failure: failure == null ? this.failure : failure(),
  );

  @override
  List<Object?> get props => [query, status, results, recent, failure];
}

class SearchBloc extends Bloc<SearchEvent, SearchState> {
  SearchBloc(this._repository, {Duration? debounce})
    : _debounce = debounce ?? const Duration(milliseconds: 250),
      super(const SearchState()) {
    on<SearchStarted>(_onStarted);
    on<SearchQueryEvent>(_onQuery, transformer: restartable());
    on<SearchResultOpened>((event, emit) => _remember(emit, state.query.text));
    on<SearchRecentRemoved>(_onRecentRemoved);
    on<SearchRecentCleared>(_onRecentCleared);
  }

  final SearchRepository _repository;
  final Duration _debounce;

  Future<void> _onStarted(
    SearchStarted event,
    Emitter<SearchState> emit,
  ) async {
    final result = await _repository.recentSearches();
    if (result case Ok(:final value)) emit(state.copyWith(recent: value));
  }

  Future<void> _onQuery(
    SearchQueryEvent event,
    Emitter<SearchState> emit,
  ) async {
    final current = state.query;
    final query = switch (event) {
      SearchTextChanged(:final text) ||
      SearchSubmitted(:final text) => SearchQuery(
        text: text,
        fileType: current.fileType,
        starredOnly: current.starredOnly,
        sort: current.sort,
      ),
      SearchFileTypeChanged(:final fileType) => SearchQuery(
        text: current.text,
        fileType: fileType,
        starredOnly: current.starredOnly,
        sort: current.sort,
      ),
      SearchStarredToggled() => SearchQuery(
        text: current.text,
        fileType: current.fileType,
        starredOnly: !current.starredOnly,
        sort: current.sort,
      ),
      SearchSortChanged(:final sort) => SearchQuery(
        text: current.text,
        fileType: current.fileType,
        starredOnly: current.starredOnly,
        sort: sort,
      ),
      SearchRefreshed() => current,
    };
    if (query.text.trim().isEmpty) {
      emit(
        state.copyWith(
          query: query,
          status: SearchStatus.idle,
          results: const SearchResults(),
          failure: () => null,
        ),
      );
      return;
    }
    emit(state.copyWith(query: query, status: SearchStatus.searching));
    // Typing waits briefly; a restart (next keystroke) cancels this one.
    if (event is SearchTextChanged) {
      await Future<void>.delayed(_debounce);
      // A newer event restarted the handler; this run is stale.
      if (emit.isDone) return;
    }
    if (event is SearchSubmitted) await _remember(emit, query.text);
    final result = await _repository.search(query);
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            status: SearchStatus.done,
            results: value,
            failure: () => null,
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(status: SearchStatus.failure, failure: () => failure),
        );
    }
  }

  Future<void> _remember(Emitter<SearchState> emit, String text) async {
    if (text.trim().isEmpty) return;
    await _repository.addRecentSearch(text);
    final result = await _repository.recentSearches();
    if (result case Ok(:final value)) emit(state.copyWith(recent: value));
  }

  Future<void> _onRecentRemoved(
    SearchRecentRemoved event,
    Emitter<SearchState> emit,
  ) async {
    emit(state.copyWith(recent: [...state.recent]..remove(event.text)));
    await _repository.removeRecentSearch(event.text);
  }

  Future<void> _onRecentCleared(
    SearchRecentCleared event,
    Emitter<SearchState> emit,
  ) async {
    emit(state.copyWith(recent: const []));
    await _repository.clearRecentSearches();
  }
}
