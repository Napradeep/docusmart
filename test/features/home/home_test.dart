import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/features/home/data/home_repository_impl.dart';
import 'package:docusmart/features/home/domain/home_repository.dart';
import 'package:docusmart/features/home/domain/home_stats.dart';
import 'package:docusmart/features/home/presentation/bloc/home_bloc.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/test_helpers.dart';

class MockHomeRepository extends Mock implements HomeRepository {}

const _emptyStats = HomeStats(documentCount: 3, folderCount: 1, usedBytes: 10);
const _dashboard = HomeDashboard(
  stats: _emptyStats,
  recent: [],
  starred: [],
  recentlyScanned: [],
  mostOpened: [],
);

void main() {
  group('HomeRepositoryImpl', () {
    late AppDatabase db;
    late TempStorageDirectories dirs;
    late AppStorageService storage;
    final now = DateTime(2026, 12, 12);

    setUp(() async {
      db = inMemoryDatabase();
      dirs = await TempStorageDirectories.create();
      storage = AppStorageService(
        directories: dirs,
        backupExclusion: RecordingBackupExclusion(),
        logger: silentLogger(),
      );
      await storage.init();
    });

    tearDown(() async {
      await db.close();
      await dirs.dispose();
    });

    Future<int> addDoc(
      String name, {
      bool deleted = false,
      bool favorite = false,
      int openCount = 0,
      DateTime? lastAccessed,
      DocumentSource source = DocumentSource.imported,
      int? folderId,
    }) => db
        .into(db.documents)
        .insert(
          DocumentsCompanion.insert(
            name: name,
            relativePath: 'Documents/$name',
            folderId: Value(folderId),
            mimeType: 'application/pdf',
            extension: 'pdf',
            fileType: DocumentFileType.pdf,
            source: source,
            sizeBytes: 1,
            checksum: name.padRight(64, '0').substring(0, 64),
            isDeleted: Value(deleted),
            isFavorite: Value(favorite),
            openCount: Value(openCount),
            lastAccessedAt: Value(lastAccessed),
            createdAt: now,
            updatedAt: now,
          ),
        );

    test('counts only items outside the recycle bin', () async {
      final folder = await db
          .into(db.folders)
          .insert(
            FoldersCompanion.insert(name: 'A', createdAt: now, updatedAt: now),
          );
      await db
          .into(db.folders)
          .insert(
            FoldersCompanion.insert(
              name: 'Old',
              isDeleted: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await addDoc('d1', folderId: folder);
      await addDoc('d2', folderId: folder);
      await addDoc('d3', deleted: true);
      await storage.resolve('Documents/d1').writeAsBytes(List.filled(2048, 0));

      final result = await HomeRepositoryImpl(
        db,
        storage,
        ErrorMapper(silentLogger()),
      ).loadDashboard();

      final stats = (result as Ok<HomeDashboard>).value.stats;
      expect(
        stats,
        const HomeStats(documentCount: 2, folderCount: 1, usedBytes: 2048),
      );
    });

    test('builds recent, starred, scanned and most opened lists', () async {
      await addDoc('old', lastAccessed: now.subtract(const Duration(days: 2)));
      await addDoc('new', lastAccessed: now, openCount: 1);
      await addDoc('star', favorite: true);
      await addDoc('scan', source: DocumentSource.scanned);
      await addDoc('popular', openCount: 7);
      await addDoc('binned', favorite: true, openCount: 9, deleted: true);

      final result = await HomeRepositoryImpl(
        db,
        storage,
        ErrorMapper(silentLogger()),
      ).loadDashboard();
      final dash = (result as Ok<HomeDashboard>).value;

      expect(dash.recent.map((d) => d.name), ['new', 'old']);
      expect(dash.starred.map((d) => d.name), ['star']);
      expect(dash.recentlyScanned.map((d) => d.name), ['scan']);
      expect(dash.mostOpened.map((d) => d.name), ['popular', 'new']);
    });

    test('returns a DatabaseFailure when the database is unusable', () async {
      await db.customStatement('DROP TABLE documents');
      final result = await HomeRepositoryImpl(
        db,
        storage,
        ErrorMapper(silentLogger()),
      ).loadDashboard();
      expect(
        result,
        isA<Err<HomeDashboard>>().having(
          (r) => r.failure,
          'failure',
          isA<DatabaseFailure>(),
        ),
      );
    });
  });

  group('HomeBloc', () {
    late MockHomeRepository repository;
    late StreamController<void> changes;

    setUp(() {
      repository = MockHomeRepository();
      changes = StreamController<void>.broadcast();
      when(() => repository.watchChanges()).thenAnswer((_) => changes.stream);
    });

    tearDown(() => changes.close());

    blocTest<HomeBloc, HomeState>(
      'emits loading then success',
      setUp: () =>
          when(() => repository.loadDashboard())
              .thenAnswer((_) async => const Ok(_dashboard)),
      build: () => HomeBloc(repository),
      act: (bloc) => bloc.add(const HomeLoadRequested()),
      expect: () => [
        const HomeState(status: HomeStatus.loading),
        const HomeState(status: HomeStatus.success, dashboard: _dashboard),
      ],
    );

    blocTest<HomeBloc, HomeState>(
      'emits failure when loading fails',
      setUp: () =>
          when(() => repository.loadDashboard())
              .thenAnswer((_) async => const Err(DatabaseFailure())),
      build: () => HomeBloc(repository),
      act: (bloc) => bloc.add(const HomeLoadRequested()),
      expect: () => [
        const HomeState(status: HomeStatus.loading),
        const HomeState(status: HomeStatus.failure, failure: DatabaseFailure()),
      ],
    );

    blocTest<HomeBloc, HomeState>(
      'ignores duplicate load requests while one is running',
      setUp: () => when(() => repository.loadDashboard()).thenAnswer((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return const Ok(_dashboard);
      }),
      build: () => HomeBloc(repository),
      act: (bloc) => bloc
        ..add(const HomeLoadRequested())
        ..add(const HomeLoadRequested()),
      wait: const Duration(milliseconds: 60),
      expect: () => [
        const HomeState(status: HomeStatus.loading),
        const HomeState(status: HomeStatus.success, dashboard: _dashboard),
      ],
      verify: (_) => verify(() => repository.loadDashboard()).called(1),
    );

    blocTest<HomeBloc, HomeState>(
      'reloads when the library changes',
      setUp: () =>
          when(() => repository.loadDashboard())
              .thenAnswer((_) async => const Ok(_dashboard)),
      build: () => HomeBloc(repository),
      act: (bloc) async {
        bloc.add(const HomeLoadRequested());
        await Future<void>.delayed(const Duration(milliseconds: 10));
        changes.add(null);
      },
      wait: const Duration(milliseconds: 20),
      verify: (_) => verify(() => repository.loadDashboard()).called(2),
    );

    blocTest<HomeBloc, HomeState>(
      'a failed refresh keeps the last content and calls onDone',
      setUp: () =>
          when(() => repository.loadDashboard())
              .thenAnswer((_) async => const Err(DatabaseFailure())),
      build: () => HomeBloc(repository),
      seed: () =>
          const HomeState(status: HomeStatus.success, dashboard: _dashboard),
      act: (bloc) async {
        var done = false;
        bloc.add(HomeRefreshRequested(onDone: () => done = true));
        await Future<void>.delayed(Duration.zero);
        expect(done, isTrue);
      },
      expect: () => [
        const HomeState(
          status: HomeStatus.success,
          dashboard: _dashboard,
          failure: DatabaseFailure(),
        ),
      ],
    );
  });
}
