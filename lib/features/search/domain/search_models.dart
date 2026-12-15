import 'package:equatable/equatable.dart';

import '../../../shared/models/document_enums.dart';
import '../../../shared/models/library_models.dart';

enum SearchSort {
  relevance('Best match'),
  name('Name'),
  newest('Newest'),
  largest('Largest');

  const SearchSort(this.label);

  final String label;
}

/// What to search for. Filters narrow document results; folders are shown
/// only when no filter is set.
final class SearchQuery extends Equatable {
  const SearchQuery({
    required this.text,
    this.fileType,
    this.starredOnly = false,
    this.sort = SearchSort.relevance,
  });

  final String text;
  final DocumentFileType? fileType;
  final bool starredOnly;
  final SearchSort sort;

  bool get hasFilters => fileType != null || starredOnly;

  @override
  List<Object?> get props => [text, fileType, starredOnly, sort];
}

/// A document that matched, and where.
final class DocumentHit extends Equatable {
  const DocumentHit({
    required this.document,
    required this.nameMatched,
    this.snippet,
    this.pageNumber,
  });

  final Document document;

  /// The name, type or other details matched.
  final bool nameMatched;

  /// Recognised text around the first match, when the text matched.
  final String? snippet;

  /// Page of [snippet] (1-based).
  final int? pageNumber;

  @override
  List<Object?> get props => [document, nameMatched, snippet, pageNumber];
}

final class SearchResults extends Equatable {
  const SearchResults({this.folders = const [], this.documents = const []});

  final List<Folder> folders;
  final List<DocumentHit> documents;

  bool get isEmpty => folders.isEmpty && documents.isEmpty;

  int get count => folders.length + documents.length;

  @override
  List<Object?> get props => [folders, documents];
}
