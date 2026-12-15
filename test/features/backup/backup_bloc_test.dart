import 'dart:async';

import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/utils/cancel_token.dart';
import 'package:docusmart/features/backup/domain/backup_models.dart';
import 'package:docusmart/features/backup/domain/backup_repository.dart';
import 'package:docusmart/features/backup/presentation/bloc/backup_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeBackupRepository implements BackupRepository {
  // Closed in tearDown.
  // ignore: close_sinks
  final history = StreamController<List<BackupHistoryEntry>>.broadcast();
  Result<BackupOutcome> backupResult = const Ok(BackupNotSaved());
  Result<BackupPreview?> checkResult = const Ok(null);
  Result<RestoreResult>? restoreResult;
  Completer<void>? gate;
  bool? restoredSettings;
  int discards = 0;

  @override
  Stream<List<BackupHistoryEntry>> watchHistory() => history.stream;

  @override
  Future<Result<BackupOutcome>> createBackup({
    CancelToken? cancelToken,
    void Function(BackupProgress progress)? onProgress,
  }) async {
    onProgress?.call(
      const BackupProgress(BackupStage.packing, done: 1, total: 4),
    );
    if (gate != null) {
      await gate!.future;
      if (cancelToken?.isCancelled ?? false) {
        return const Err(CancelledFailure());
      }
    }
    return backupResult;
  }

  @override
  Future<Result<BackupPreview?>> pickAndCheck({
    CancelToken? cancelToken,
    void Function(BackupProgress progress)? onProgress,
  }) async => checkResult;

  @override
  Future<Result<RestoreResult>> restore({
    required bool restoreSettings,
    void Function(BackupProgress progress)? onProgress,
  }) async {
    restoredSettings = restoreSettings;
    return restoreResult ?? const Err(InvalidInputFailure('none'));
  }

  @override
  Future<void> discardPending() async => discards++;
}

final preview = BackupPreview(
  fileName: 'b.zip',
  createdAt: DateTime(2026, 12, 13),
  documentCount: 3,
  folderCount: 1,
  ocrPageCount: 0,
  vaultFileCount: 0,
  totalBytes: 10,
  hasSettings: true,
  vaultMode: VaultRestoreMode.none,
  alreadyInLibrary: 0,
);

void main() {
  late FakeBackupRepository repo;
  late BackupBloc bloc;

  setUp(() {
    repo = FakeBackupRepository();
    bloc = BackupBloc(repo)..add(const BackupStarted());
  });

  tearDown(() async {
    await bloc.close();
    await repo.history.close();
  });

  Future<BackupState> next(bool Function(BackupState) test) =>
      bloc.stream.firstWhere(test).timeout(const Duration(seconds: 5));

  String? text(BackupState s) => switch (s.notice) {
    BackupMessage(:final text) => text,
    _ => null,
  };

  test('history arrives from the repository', () async {
    await Future<void>.delayed(Duration.zero);
    repo.history.add(const []);
    final s = await next((s) => s.historyStatus == HistoryStatus.ready);
    expect(s.history, isEmpty);
  });

  test(
    'saved message counts documents, vault files and missing files',
    () async {
      repo.backupResult = const Ok(
        BackupSaved(
          fileName: 'x.zip',
          sizeBytes: 9,
          documentCount: 2,
          vaultFileCount: 1,
          missingFiles: 1,
        ),
      );
      bloc.add(const BackupCreateRequested());
      final s = await next((s) => s.notice != null);
      expect(
        text(s),
        'Backup saved: 2 documents and 1 vault file. 1 file was missing and '
        'not included.',
      );
      expect(s.isBusy, isFalse);
    },
  );

  test('stop while packing reports it', () async {
    repo.gate = Completer<void>();
    bloc.add(const BackupCreateRequested());
    await next((s) => s.progress?.stage == BackupStage.packing);
    expect(bloc.state.canCancel, isTrue);
    bloc.add(const BackupCancelRequested());
    await Future<void>.delayed(Duration.zero);
    repo.gate!.complete();
    final s = await next((s) => s.notice != null);
    expect(text(s), 'Backup stopped.');
  });

  test('checked backup, settings choice is passed to restore', () async {
    repo
      ..checkResult = Ok(preview)
      ..restoreResult = const Ok(
        RestoreResult(
          documentsRestored: 3,
          documentsSkipped: 0,
          foldersCreated: 1,
          vaultFilesRestored: 0,
          vaultSkipped: 0,
          settingsRestored: true,
        ),
      );
    bloc.add(const RestorePickRequested());
    await next((s) => s.preview != null);
    bloc.add(const RestoreSettingsToggled(true));
    await next((s) => s.restoreSettings);
    bloc.add(const RestoreConfirmed());
    final s = await next((s) => s.notice is RestoreFinished);
    expect(repo.restoredSettings, isTrue);
    expect(s.preview, isNull);
  });

  test('dismissing a checked backup discards its files', () async {
    repo.checkResult = Ok(preview);
    bloc.add(const RestorePickRequested());
    await next((s) => s.preview != null);
    final before = repo.discards;
    bloc.add(const RestorePreviewDismissed());
    await next((s) => s.preview == null);
    expect(repo.discards, before + 1);
  });

  test('a damaged backup shows its message', () async {
    repo.checkResult = Err(
      BackupFailure(const BackupFormatException(BackupProblem.damaged).message),
    );
    bloc.add(const RestorePickRequested());
    final s = await next((s) => s.notice != null);
    expect(text(s), contains('damaged'));
    expect(s.preview, isNull);
  });
}
