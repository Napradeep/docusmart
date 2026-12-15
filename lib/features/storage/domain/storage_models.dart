import 'package:equatable/equatable.dart';

/// Areas of DocuSmart's storage shown in the storage screen.
enum StorageCategory {
  documents('Imported files', 'Files you added from your phone'),
  scanned('Scans', 'Documents from the scanner'),
  converted('Created files', 'PDFs and images made with tools'),
  exports('Text exports', 'Files saved from text recognition'),
  vault('Vault', 'Encrypted private files'),
  backups('Backups', 'Backup files kept in the app'),
  database('Library data', 'Folders, names and searchable text'),
  temporary('Temporary files', 'Work in progress; safe to clear');

  const StorageCategory(this.label, this.description);

  final String label;
  final String description;
}

final class StorageReport extends Equatable {
  const StorageReport({
    required this.categories,
    this.deviceTotalBytes,
    this.deviceFreeBytes,
  });

  /// Bytes per category, largest first.
  final List<(StorageCategory, int)> categories;

  /// Null when the platform does not report it.
  final int? deviceTotalBytes;
  final int? deviceFreeBytes;

  int get appBytes => categories.fold(0, (sum, c) => sum + c.$2);

  /// Space used on the device by everything, DocuSmart included.
  int? get deviceUsedBytes {
    final total = deviceTotalBytes;
    final free = deviceFreeBytes;
    if (total == null || free == null || free > total) return null;
    return total - free;
  }

  int bytesOf(StorageCategory category) {
    for (final (c, bytes) in categories) {
      if (c == category) return bytes;
    }
    return 0;
  }

  @override
  List<Object?> get props => [categories, deviceTotalBytes, deviceFreeBytes];
}
