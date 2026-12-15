import 'dart:convert';

import '../../../core/errors/app_exception.dart';
import '../../../shared/models/document_enums.dart';

/// The DocuSmart backup file: a ZIP holding
///
/// - `manifest.json`: format, version, counts and the size and SHA-256 of
///   every other entry;
/// - `data/library.json`: folders, document metadata, stars, bookmarks,
///   history, recognised text and the vault's (encrypted) item records;
/// - `data/settings.json`: app settings;
/// - `files/<name>`: document files;
/// - `vault/vault.json` and `vault/<name>.dsv`: the vault, still encrypted.
///
/// Readers accept only these paths, so an archive cannot write anywhere
/// else (no path traversal).
abstract final class BackupFormat {
  static const String formatName = 'docusmart-backup';

  /// Bump when the layout changes; readers refuse newer versions.
  static const int version = 1;

  static const String manifestPath = 'manifest.json';
  static const String libraryPath = 'data/library.json';
  static const String settingsPath = 'data/settings.json';
  static const String vaultConfigPath = 'vault/vault.json';
  static const String filesDir = 'files';
  static const String vaultDir = 'vault';

  /// manifest.json larger than this is not a real manifest.
  static const int maxManifestBytes = 16 * 1024 * 1024;

  static final RegExp _allowed = RegExp(
    r'^(data/(library|settings)\.json'
    r'|files/[A-Za-z0-9_-]{1,64}(\.[A-Za-z0-9]{1,10})?'
    r'|vault/vault\.json'
    r'|vault/[A-Za-z0-9_-]{1,64}\.dsv)$',
  );

  static bool isAllowedPath(String path) => _allowed.hasMatch(path);

  static String fileEntry(String storedFileName) => '$filesDir/$storedFileName';

  static String vaultEntry(String storedFileName) =>
      '$vaultDir/$storedFileName';

  static final RegExp _sha256 = RegExp(r'^[0-9a-f]{64}$');
}

/// One entry listed in the manifest.
final class ManifestEntry {
  const ManifestEntry({
    required this.path,
    required this.size,
    required this.sha256,
  });

  final String path;
  final int size;
  final String sha256;

  Map<String, Object?> toJson() => {
    'path': path,
    'size': size,
    'sha256': sha256,
  };
}

final class BackupManifest {
  const BackupManifest({
    required this.createdAt,
    required this.entries,
    required this.documentCount,
    required this.folderCount,
    required this.vaultFileCount,
    this.formatVersion = BackupFormat.version,
  });

  final int formatVersion;
  final DateTime createdAt;
  final List<ManifestEntry> entries;
  final int documentCount;
  final int folderCount;
  final int vaultFileCount;

  int get totalBytes => entries.fold(0, (sum, e) => sum + e.size);

  Map<String, Object?> toJson() => {
    'format': BackupFormat.formatName,
    'formatVersion': formatVersion,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'app': 'DocuSmart',
    'counts': {
      'documents': documentCount,
      'folders': folderCount,
      'vaultFiles': vaultFileCount,
    },
    'files': [for (final e in entries) e.toJson()],
  };

  /// Throws [BackupFormatException] unless [json] is a manifest this
  /// version can read.
  static BackupManifest fromJson(Object? json) {
    final map = _map(json, 'manifest');
    if (map['format'] != BackupFormat.formatName) {
      throw const BackupFormatException(BackupProblem.notABackup);
    }
    final version = map['formatVersion'];
    if (version is! int || version < 1) {
      throw const BackupFormatException(BackupProblem.damaged);
    }
    if (version > BackupFormat.version) {
      throw const BackupFormatException(BackupProblem.newerVersion);
    }
    final counts = _map(map['counts'], 'counts');
    final seen = <String>{};
    final entries = <ManifestEntry>[];
    for (final raw in _list(map['files'], 'files')) {
      final e = _map(raw, 'file');
      final path = _string(e['path'], 'path');
      final size = _int(e['size'], 'size');
      final hash = _string(e['sha256'], 'sha256');
      if (!BackupFormat.isAllowedPath(path) ||
          size < 0 ||
          !BackupFormat._sha256.hasMatch(hash) ||
          !seen.add(path)) {
        throw const BackupFormatException(BackupProblem.damaged);
      }
      entries.add(ManifestEntry(path: path, size: size, sha256: hash));
    }
    if (!seen.contains(BackupFormat.libraryPath)) {
      throw const BackupFormatException(BackupProblem.damaged);
    }
    return BackupManifest(
      formatVersion: version,
      createdAt: _date(map['createdAt'], 'createdAt'),
      entries: entries,
      documentCount: _int(counts['documents'], 'documents'),
      folderCount: _int(counts['folders'], 'folders'),
      vaultFileCount: _int(counts['vaultFiles'], 'vaultFiles'),
    );
  }

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}

final class BackupFolder {
  const BackupFolder({
    required this.id,
    required this.name,
    required this.parentId,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String name;
  final int? parentId;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'parentId': parentId,
    'createdAt': _iso(createdAt),
    'updatedAt': _iso(updatedAt),
  };

  static BackupFolder fromJson(Object? json) {
    final m = _map(json, 'folder');
    return BackupFolder(
      id: _int(m['id'], 'id'),
      name: _name(m['name']),
      parentId: _intOrNull(m['parentId'], 'parentId'),
      createdAt: _date(m['createdAt'], 'createdAt'),
      updatedAt: _date(m['updatedAt'], 'updatedAt'),
    );
  }
}

final class BackupDocument {
  const BackupDocument({
    required this.id,
    required this.name,
    required this.folderId,
    required this.entry,
    required this.mimeType,
    required this.extension,
    required this.fileType,
    required this.source,
    required this.sizeBytes,
    required this.checksum,
    required this.pageCount,
    required this.lastPage,
    required this.openCount,
    required this.isFavorite,
    required this.lastAccessedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String name;
  final int? folderId;

  /// Path of the file inside the archive (`files/...`).
  final String entry;
  final String mimeType;
  final String extension;
  final DocumentFileType fileType;
  final DocumentSource source;
  final int sizeBytes;
  final String checksum;
  final int? pageCount;
  final int lastPage;
  final int openCount;
  final bool isFavorite;
  final DateTime? lastAccessedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'folderId': folderId,
    'file': entry,
    'mimeType': mimeType,
    'extension': extension,
    'fileType': fileType.name,
    'source': source.name,
    'sizeBytes': sizeBytes,
    'checksum': checksum,
    'pageCount': pageCount,
    'lastPage': lastPage,
    'openCount': openCount,
    'isFavorite': isFavorite,
    'lastAccessedAt': lastAccessedAt == null ? null : _iso(lastAccessedAt!),
    'createdAt': _iso(createdAt),
    'updatedAt': _iso(updatedAt),
  };

  static BackupDocument fromJson(Object? json) {
    final m = _map(json, 'document');
    final entry = _string(m['file'], 'file');
    final checksum = _string(m['checksum'], 'checksum');
    if (!entry.startsWith('${BackupFormat.filesDir}/') ||
        !BackupFormat.isAllowedPath(entry) ||
        !BackupFormat._sha256.hasMatch(checksum)) {
      throw const BackupFormatException(BackupProblem.damaged);
    }
    final accessed = m['lastAccessedAt'];
    return BackupDocument(
      id: _int(m['id'], 'id'),
      name: _name(m['name']),
      folderId: _intOrNull(m['folderId'], 'folderId'),
      entry: entry,
      mimeType: _string(m['mimeType'], 'mimeType'),
      extension: _string(m['extension'], 'extension'),
      // Unknown values from a later version fall back safely.
      fileType: _enumOr(
        DocumentFileType.values,
        m['fileType'],
        DocumentFileType.other,
      ),
      source: _enumOr(
        DocumentSource.values,
        m['source'],
        DocumentSource.imported,
      ),
      sizeBytes: _int(m['sizeBytes'], 'sizeBytes'),
      checksum: checksum,
      pageCount: _intOrNull(m['pageCount'], 'pageCount'),
      lastPage: _int(m['lastPage'], 'lastPage'),
      openCount: _int(m['openCount'], 'openCount'),
      isFavorite: m['isFavorite'] == true,
      lastAccessedAt: accessed == null ? null : _date(accessed, 'accessed'),
      createdAt: _date(m['createdAt'], 'createdAt'),
      updatedAt: _date(m['updatedAt'], 'updatedAt'),
    );
  }
}

final class BackupBookmark {
  const BackupBookmark({
    required this.documentId,
    required this.pageNo,
    required this.label,
    required this.createdAt,
  });

  final int documentId;
  final int pageNo;
  final String? label;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'documentId': documentId,
    'pageNo': pageNo,
    'label': label,
    'createdAt': _iso(createdAt),
  };

  static BackupBookmark fromJson(Object? json) {
    final m = _map(json, 'bookmark');
    final label = m['label'];
    return BackupBookmark(
      documentId: _int(m['documentId'], 'documentId'),
      pageNo: _int(m['pageNo'], 'pageNo'),
      label: label == null ? null : _string(label, 'label'),
      createdAt: _date(m['createdAt'], 'createdAt'),
    );
  }
}

final class BackupHistoryItem {
  const BackupHistoryItem({
    required this.documentId,
    required this.action,
    required this.occurredAt,
  });

  final int documentId;
  final DocumentAction action;
  final DateTime occurredAt;

  Map<String, Object?> toJson() => {
    'documentId': documentId,
    'action': action.name,
    'occurredAt': _iso(occurredAt),
  };

  /// Null for an action this version does not know.
  static BackupHistoryItem? fromJson(Object? json) {
    final m = _map(json, 'history');
    final action = DocumentAction.values
        .where((a) => a.name == m['action'])
        .firstOrNull;
    if (action == null) return null;
    return BackupHistoryItem(
      documentId: _int(m['documentId'], 'documentId'),
      action: action,
      occurredAt: _date(m['occurredAt'], 'occurredAt'),
    );
  }
}

final class BackupOcrPage {
  const BackupOcrPage({
    required this.documentId,
    required this.pageNo,
    required this.text,
    required this.language,
    required this.createdAt,
    required this.updatedAt,
  });

  final int documentId;
  final int pageNo;
  final String text;
  final String language;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'documentId': documentId,
    'pageNo': pageNo,
    'text': text,
    'language': language,
    'createdAt': _iso(createdAt),
    'updatedAt': _iso(updatedAt),
  };

  static BackupOcrPage fromJson(Object? json) {
    final m = _map(json, 'ocrPage');
    return BackupOcrPage(
      documentId: _int(m['documentId'], 'documentId'),
      pageNo: _int(m['pageNo'], 'pageNo'),
      text: _string(m['text'], 'text'),
      language: _string(m['language'], 'language'),
      createdAt: _date(m['createdAt'], 'createdAt'),
      updatedAt: _date(m['updatedAt'], 'updatedAt'),
    );
  }
}

/// A vault item record. Its metadata stays encrypted.
final class BackupVaultItem {
  const BackupVaultItem({
    required this.storedFileName,
    required this.encryptedMetadata,
    required this.encryptedSizeBytes,
    required this.createdAt,
  });

  final String storedFileName;
  final List<int> encryptedMetadata;
  final int encryptedSizeBytes;
  final DateTime createdAt;

  String get entry => BackupFormat.vaultEntry(storedFileName);

  Map<String, Object?> toJson() => {
    'storedFileName': storedFileName,
    'encryptedMetadata': base64Encode(encryptedMetadata),
    'encryptedSizeBytes': encryptedSizeBytes,
    'createdAt': _iso(createdAt),
  };

  static BackupVaultItem fromJson(Object? json) {
    final m = _map(json, 'vaultItem');
    final name = _string(m['storedFileName'], 'storedFileName');
    if (!BackupFormat.isAllowedPath(BackupFormat.vaultEntry(name)) ||
        name == 'vault.json') {
      throw const BackupFormatException(BackupProblem.damaged);
    }
    final List<int> metadata;
    try {
      metadata = base64Decode(_string(m['encryptedMetadata'], 'metadata'));
    } on FormatException {
      throw const BackupFormatException(BackupProblem.damaged);
    }
    return BackupVaultItem(
      storedFileName: name,
      encryptedMetadata: metadata,
      encryptedSizeBytes: _int(m['encryptedSizeBytes'], 'size'),
      createdAt: _date(m['createdAt'], 'createdAt'),
    );
  }
}

/// Everything in `data/library.json`.
final class BackupLibrary {
  const BackupLibrary({
    this.folders = const [],
    this.documents = const [],
    this.bookmarks = const [],
    this.history = const [],
    this.ocrPages = const [],
    this.vaultItems = const [],
  });

  final List<BackupFolder> folders;
  final List<BackupDocument> documents;
  final List<BackupBookmark> bookmarks;
  final List<BackupHistoryItem> history;
  final List<BackupOcrPage> ocrPages;
  final List<BackupVaultItem> vaultItems;

  String encode() => jsonEncode({
    'folders': [for (final f in folders) f.toJson()],
    'documents': [for (final d in documents) d.toJson()],
    'bookmarks': [for (final b in bookmarks) b.toJson()],
    'history': [for (final h in history) h.toJson()],
    'ocrPages': [for (final o in ocrPages) o.toJson()],
    'vaultItems': [for (final v in vaultItems) v.toJson()],
  });

  /// Throws [BackupFormatException] for anything malformed or
  /// inconsistent (for example a document in a folder that is not there).
  static BackupLibrary decode(String source) {
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException {
      throw const BackupFormatException(BackupProblem.damaged);
    }
    final m = _map(json, 'library');
    List<Object?> list(String key) =>
        m[key] == null ? const [] : _list(m[key], key);
    final library = BackupLibrary(
      folders: [for (final f in list('folders')) BackupFolder.fromJson(f)],
      documents: [
        for (final d in list('documents')) BackupDocument.fromJson(d),
      ],
      bookmarks: [
        for (final b in list('bookmarks')) BackupBookmark.fromJson(b),
      ],
      history: [
        for (final h in list('history')) ?BackupHistoryItem.fromJson(h),
      ],
      ocrPages: [for (final o in list('ocrPages')) BackupOcrPage.fromJson(o)],
      vaultItems: [
        for (final v in list('vaultItems')) BackupVaultItem.fromJson(v),
      ],
    );
    library._checkReferences();
    return library;
  }

  void _checkReferences() {
    final folderIds = {for (final f in folders) f.id};
    final docIds = {for (final d in documents) d.id};
    final ok =
        folderIds.length == folders.length &&
        docIds.length == documents.length &&
        folders.every(
          (f) => f.parentId == null || folderIds.contains(f.parentId),
        ) &&
        documents.every(
          (d) => d.folderId == null || folderIds.contains(d.folderId),
        ) &&
        bookmarks.every((b) => docIds.contains(b.documentId)) &&
        history.every((h) => docIds.contains(h.documentId)) &&
        ocrPages.every((o) => docIds.contains(o.documentId)) &&
        _foldersAreATree();
    if (!ok) throw const BackupFormatException(BackupProblem.damaged);
  }

  /// No folder may be its own ancestor.
  bool _foldersAreATree() {
    final parent = {for (final f in folders) f.id: f.parentId};
    for (final f in folders) {
      var steps = 0;
      int? current = f.parentId;
      while (current != null) {
        if (++steps > folders.length) return false;
        current = parent[current];
      }
    }
    return true;
  }

  /// Folders ordered so every parent comes before its children.
  List<BackupFolder> foldersParentsFirst() {
    final byParent = <int?, List<BackupFolder>>{};
    for (final f in folders) {
      (byParent[f.parentId] ??= []).add(f);
    }
    final ordered = <BackupFolder>[];
    void visit(int? parentId) {
      for (final f in byParent[parentId] ?? const <BackupFolder>[]) {
        ordered.add(f);
        visit(f.id);
      }
    }

    visit(null);
    return ordered;
  }
}

/// `data/settings.json`: preference key to value.
abstract final class BackupSettings {
  static String encode(Map<String, String> settings) => jsonEncode(settings);

  /// Keeps only [allowedKeys] with string values.
  static Map<String, String> decode(String source, Set<String> allowedKeys) {
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException {
      throw const BackupFormatException(BackupProblem.damaged);
    }
    final m = _map(json, 'settings');
    return {
      for (final MapEntry(:key, :value) in m.entries)
        if (allowedKeys.contains(key) && value is String) key: value,
    };
  }
}

// --------------------------------------------------------------- helpers

String _iso(DateTime d) => d.toUtc().toIso8601String();

Never _bad(String what) =>
    throw const BackupFormatException(BackupProblem.damaged);

Map<String, Object?> _map(Object? v, String what) =>
    v is Map ? v.cast<String, Object?>() : _bad(what);

List<Object?> _list(Object? v, String what) =>
    v is List ? v.cast<Object?>() : _bad(what);

String _string(Object? v, String what) => v is String ? v : _bad(what);

int _int(Object? v, String what) => v is int ? v : _bad(what);

int? _intOrNull(Object? v, String what) =>
    v == null ? null : (v is int ? v : _bad(what));

DateTime _date(Object? v, String what) {
  final parsed = v is String ? DateTime.tryParse(v) : null;
  return parsed?.toLocal() ?? _bad(what);
}

/// Display names: non-empty and not absurdly long. They are only stored in
/// the database, never used as paths.
String _name(Object? v) {
  final s = _string(v, 'name').trim();
  if (s.isEmpty || s.length > 255) _bad('name');
  return s;
}

T _enumOr<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.where((v) => v.name == name).firstOrNull ?? fallback;
