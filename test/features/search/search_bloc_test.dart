import 'package:bloc_test/bloc_test.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/features/search/domain/search_models.dart';
import 'package:docusmart/features/search/domain/search_repository.dart';
import 'package:docusmart/features/search/presentation/bloc/search_bloc.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeSearchRepository implements SearchRepository {
  final List<SearchQuery> queries = [];
  final List<String> recent = ['electricity', 'tax 2025'];
  Result<SearchResults> next = const Ok(SearchResults());

  @override
  Future<Result<SearchResults>> search(SearchQuery query) async {
    queries.add(query);
    return next;
  }

  @override
  Future<Result<List<String>>> recentSearches() async => Ok([...recent]);

  @override
  Future<void> addRecentSearch(String query) async {
    recent
      ..remove(query)
      ..insert(0, query);
  }

  @override
  Future<Result<void>> removeRecentSearch(String query) async {
    recent.remove(query);
    return const Ok(null);
  }

  @override
  Future<Result<void>> clearRecentSearches() async {
    recent.clear();
    return const Ok(null);
  }
}

void main() {
  late FakeSearchRepository repo;

  setUp(() => repo = FakeSearchRepository());

  SearchBloc build() =>
      SearchBloc(repo, debounce: const Duration(milliseconds: 20));

  blocTest<SearchBloc, SearchState>(
    'typing is debounced: only the last text is searched',
    build: build,
    act: (bloc) async {
      bloc
        ..add(const SearchTextChanged('e'))
        ..add(const SearchTextChanged('el'))
        ..add(const SearchTextChanged('ele'));
    },
    wait: const Duration(milliseconds: 80),
    verify: (bloc) {
      expect(repo.queries.map((q) => q.text), ['ele']);
      expect(bloc.state.status, SearchStatus.done);
      // Typing alone does not add to recent searches.
      expect(repo.recent, isNot(contains('ele')));
    },
  );

  blocTest<SearchBloc, SearchState>(
    'recent searches load; suggestions come from them',
    build: build,
    act: (bloc) async {
      bloc.add(const SearchStarted());
      await Future<void>.delayed(Duration.zero);
      bloc.add(const SearchTextChanged('tax'));
    },
    wait: const Duration(milliseconds: 50),
    verify: (bloc) {
      expect(bloc.state.recent, ['electricity', 'tax 2025']);
      expect(bloc.state.suggestions, ['tax 2025']);
    },
  );

  blocTest<SearchBloc, SearchState>(
    'submit searches at once and remembers; filters and sort re-run',
    build: build,
    act: (bloc) async {
      bloc.add(const SearchSubmitted('bill'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      bloc.add(const SearchFileTypeChanged(DocumentFileType.pdf));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      bloc.add(const SearchStarredToggled());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      bloc.add(const SearchSortChanged(SearchSort.name));
    },
    wait: const Duration(milliseconds: 30),
    verify: (bloc) {
      expect(repo.recent.first, 'bill');
      expect(
        repo.queries.last,
        const SearchQuery(
          text: 'bill',
          fileType: DocumentFileType.pdf,
          starredOnly: true,
          sort: SearchSort.name,
        ),
      );
      expect(repo.queries, hasLength(4));
    },
  );

  blocTest<SearchBloc, SearchState>(
    'clearing the text returns to idle without searching',
    build: build,
    act: (bloc) => bloc.add(const SearchTextChanged('  ')),
    wait: const Duration(milliseconds: 40),
    verify: (bloc) {
      expect(repo.queries, isEmpty);
      expect(bloc.state.status, SearchStatus.idle);
    },
  );

  blocTest<SearchBloc, SearchState>(
    'failures are shown; recent searches can be removed and cleared',
    setUp: () => repo.next = const Err(DatabaseFailure()),
    build: build,
    act: (bloc) async {
      bloc.add(const SearchStarted());
      bloc.add(const SearchSubmitted('x'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(bloc.state.status, SearchStatus.failure);
      bloc.add(const SearchRecentRemoved('electricity'));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.recent, isNot(contains('electricity')));
      bloc.add(const SearchRecentCleared());
    },
    wait: const Duration(milliseconds: 10),
    verify: (bloc) {
      expect(bloc.state.recent, isEmpty);
      expect(repo.recent, isEmpty);
    },
  );
}
