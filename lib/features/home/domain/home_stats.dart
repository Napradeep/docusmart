import 'package:equatable/equatable.dart';

import '../../../shared/models/library_models.dart';

/// Library summary shown on Home. Vault items are never counted.
final class HomeStats extends Equatable {
  const HomeStats({
    required this.documentCount,
    required this.folderCount,
    required this.usedBytes,
  });

  final int documentCount;
  final int folderCount;

  /// Bytes used by all app files on disk.
  final int usedBytes;

  bool get isLibraryEmpty => documentCount == 0 && folderCount == 0;

  @override
  List<Object?> get props => [documentCount, folderCount, usedBytes];
}

/// Everything Home shows. All lists exclude the recycle bin and the vault.
final class HomeDashboard extends Equatable {
  const HomeDashboard({
    required this.stats,
    required this.recent,
    required this.starred,
    required this.recentlyScanned,
    required this.mostOpened,
  });

  final HomeStats stats;
  final List<Document> recent;
  final List<Document> starred;
  final List<Document> recentlyScanned;
  final List<Document> mostOpened;

  @override
  List<Object?> get props => [
    stats,
    recent,
    starred,
    recentlyScanned,
    mostOpened,
  ];
}
