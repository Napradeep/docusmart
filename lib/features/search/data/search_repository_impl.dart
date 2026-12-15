import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/mappers.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/app_logger.dart';
import '../../../shared/models/library_models.dart';
import '../domain/search_models.dart';
import '../domain/search_repository.dart';

class SearchRepositoryImpl implements SearchRepository {
  SearchRepositoryImpl(
    this._db,
    this._errors,
    this._logger, {
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  static const int maxResults = 200;
  static const int maxRecentSearches = 20;

  final AppDatabase _db;
  final ErrorMapper _errors;
  final AppLogger _logger;
  final DateTime Function() _now;

  @override
  Future<Result<SearchResults>> search(SearchQuery query) =>
      _errors.guard('search', () async {
        // Zero-width joiners are invisible and are not stored in OCR text.
        final text = query.text.replaceAll(RegExp('[\u200c\u200d]'), '').trim();
        if (text.isEmpty) return const SearchResults();
        final pattern = '%${escapeLike(text)}%';
        final lower = text.toLowerCase();

        final filters = StringBuffer();
        final filterVars = <Variable<Object>>[];
        if (query.fileType != null) {
          filters.write(' AND d.file_type = ?');
          filterVars.add(Variable.withString(query.fileType!.name));
        }
        if (query.starredOnly) filters.write(' AND d.is_favorite = 1');

        // Names, extensions and MIME types.
        final byName = await _db
            .customSelect(
              'SELECT d.* FROM documents d WHERE d.is_deleted = 0 AND '
              "(d.name LIKE ? ESCAPE '\\' OR lower(d.extension) = ? OR "
              "d.mime_type LIKE ? ESCAPE '\\')$filters "
              'LIMIT $maxResults',
              variables: [
                Variable.withString(pattern),
                Variable.withString(lower.replaceFirst(RegExp(r'^\.'), '')),
                Variable.withString(pattern),
                ...filterVars,
              ],
              readsFrom: {_db.documents},
            )
            .get();

        // Recognised text, through the trigram full-text index.
        final byText = await _db
            .customSelect(
              'SELECT d.*, s.page_no AS hit_page, s.body AS hit_body '
              'FROM search_index s JOIN documents d ON d.id = s.document_id '
              "WHERE s.body LIKE ? ESCAPE '\\' AND d.is_deleted = 0$filters "
              'ORDER BY d.id, s.page_no LIMIT ${maxResults * 2}',
              variables: [Variable.withString(pattern), ...filterVars],
              readsFrom: {_db.documents, _db.ocrPages},
            )
            .get();

        final hits = <int, DocumentHit>{};
        for (final row in byName) {
          final doc = _db.documents.map(row.data).toEntity();
          hits[doc.id] = DocumentHit(document: doc, nameMatched: true);
        }
        for (final row in byText) {
          final doc = _db.documents.map(row.data).toEntity();
          final existing = hits[doc.id];
          if (existing?.snippet != null) continue; // First page wins.
          hits[doc.id] = DocumentHit(
            document: doc,
            nameMatched: existing?.nameMatched ?? false,
            snippet: snippetAround(row.read<String>('hit_body'), text),
            pageNumber: row.read<int>('hit_page'),
          );
        }

        var folders = <Folder>[];
        if (!query.hasFilters) {
          final rows =
              await (_db.select(_db.folders)
                    ..where(
                      (f) =>
                          f.isDeleted.equals(false) &
                          f.name.like(pattern, escapeChar: r'\'),
                    )
                    ..orderBy([(f) => OrderingTerm.asc(f.name)])
                    ..limit(maxResults))
                  .get();
          folders = [for (final row in rows) row.toEntity()];
          if (query.sort == SearchSort.relevance) {
            folders.sort(
              (a, b) => _nameScore(b.name, lower) - _nameScore(a.name, lower),
            );
          }
        }

        final documents = hits.values.take(maxResults).toList()
          ..sort((a, b) => _compare(a, b, query.sort, lower));
        return SearchResults(folders: folders, documents: documents);
      });

  static int _nameScore(String name, String lower) {
    final n = name.toLowerCase();
    if (n == lower) return 100;
    if (n.startsWith(lower)) return 80;
    if (n.contains(' $lower') || n.contains('_$lower')) return 70;
    if (n.contains(lower)) return 60;
    return 0;
  }

  static int _relevance(DocumentHit hit, String lower) {
    final name = _nameScore(hit.document.name, lower);
    final base = name > 0 ? name : (hit.nameMatched ? 40 : 0);
    return base + (hit.snippet != null ? 20 : 0);
  }

  static int _compare(
    DocumentHit a,
    DocumentHit b,
    SearchSort sort,
    String lower,
  ) {
    final da = a.document;
    final db = b.document;
    final byDate = (db.lastAccessedAt ?? db.updatedAt).compareTo(
      da.lastAccessedAt ?? da.updatedAt,
    );
    return switch (sort) {
      SearchSort.relevance => switch (_relevance(b, lower) -
          _relevance(a, lower)) {
        0 => byDate,
        final diff => diff,
      },
      SearchSort.name => da.name.toLowerCase().compareTo(db.name.toLowerCase()),
      SearchSort.newest => db.createdAt.compareTo(da.createdAt),
      SearchSort.largest => db.sizeBytes.compareTo(da.sizeBytes),
    };
  }

  @override
  Future<Result<List<String>>> recentSearches() =>
      _errors.guard('recentSearches', () async {
        final rows =
            await (_db.select(_db.searchHistory)
                  ..orderBy([(h) => OrderingTerm.desc(h.searchedAt)])
                  ..limit(maxRecentSearches))
                .get();
        return [for (final row in rows) row.query];
      });

  @override
  Future<void> addRecentSearch(String query) async {
    final text = query.trim();
    if (text.isEmpty) return;
    try {
      await _db.transaction(() async {
        await _db
            .into(_db.searchHistory)
            .insert(
              SearchHistoryCompanion.insert(query: text, searchedAt: _now()),
              onConflict: DoUpdate(
                (_) => SearchHistoryCompanion(searchedAt: Value(_now())),
                target: [_db.searchHistory.query],
              ),
            );
        await _db.customStatement(
          'DELETE FROM search_history WHERE id NOT IN (SELECT id FROM '
          'search_history ORDER BY searched_at DESC LIMIT ?)',
          [maxRecentSearches],
        );
      });
    } on Object catch (error) {
      _logger.warning('Recent search was not saved', error: error);
    }
  }

  @override
  Future<Result<void>> removeRecentSearch(String query) =>
      _errors.guard('removeRecentSearch', () async {
        await (_db.delete(
          _db.searchHistory,
        )..where((h) => h.query.equals(query))).go();
      });

  @override
  Future<Result<void>> clearRecentSearches() =>
      _errors.guard('clearRecentSearches', () async {
        await _db.delete(_db.searchHistory).go();
      });
}

/// Escapes `%`, `_` and `\` for a LIKE pattern that uses `ESCAPE '\'`.
String escapeLike(String text) =>
    text.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');

/// About one line of [body] around the first match of [query], on a
/// single line, with "…" where text was cut.
String snippetAround(
  String body,
  String query, {
  int before = 40,
  int after = 90,
}) {
  final flat = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  final index = flat.toLowerCase().indexOf(query.toLowerCase());
  if (index < 0) {
    return flat.length <= before + after
        ? flat
        : '${flat.substring(0, before + after)}…';
  }
  var start = (index - before).clamp(0, flat.length);
  var end = (index + query.length + after).clamp(0, flat.length);
  // Do not cut inside a word when a space is close.
  if (start > 0) {
    final space = flat.indexOf(' ', start);
    if (space >= 0 && space < index) start = space + 1;
  }
  if (end < flat.length) {
    final space = flat.lastIndexOf(' ', end);
    if (space > index + query.length) end = space;
  }
  return '${start > 0 ? '…' : ''}${flat.substring(start, end)}'
      '${end < flat.length ? '…' : ''}';
}
