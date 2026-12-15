import '../../../core/errors/result.dart';
import 'search_models.dart';

/// Searches the library (never the vault): document names, types and
/// details, folder names, and recognised text.
abstract interface class SearchRepository {
  Future<Result<SearchResults>> search(SearchQuery query);

  /// Most recent first.
  Future<Result<List<String>>> recentSearches();

  /// Remembers [query] as a recent search.
  Future<void> addRecentSearch(String query);

  Future<Result<void>> removeRecentSearch(String query);

  Future<Result<void>> clearRecentSearches();
}
