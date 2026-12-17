import 'dart:io';

import 'package:cryptography_flutter/cryptography_flutter.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;

import '../../features/backup/data/backup_archiver.dart';
import '../../features/backup/data/backup_destination.dart';
import '../../features/backup/data/backup_repository_impl.dart';
import '../../features/backup/domain/backup_repository.dart';
import '../../features/backup/presentation/bloc/backup_bloc.dart';
import '../../features/files/data/file_picker_service.dart';
import '../../features/files/data/file_repository_impl.dart';
import '../../features/files/data/files_view_preferences.dart';
import '../../features/files/domain/file_repository.dart';
import '../../features/files/presentation/bloc/file_operations_bloc.dart';
import '../../features/home/data/home_repository_impl.dart';
import '../../features/home/domain/home_repository.dart';
import '../../features/home/presentation/bloc/home_bloc.dart';
import '../../features/ocr/data/ocr_engine.dart';
import '../../features/ocr/data/ocr_preferences.dart';
import '../../features/ocr/data/ocr_repository_impl.dart';
import '../../features/ocr/data/pdf_page_reader.dart';
import '../../features/ocr/data/text_pdf_writer.dart';
import '../../features/ocr/domain/ocr_models.dart';
import '../../features/ocr/domain/ocr_repository.dart';
import '../../features/ocr/presentation/bloc/ocr_bloc.dart';
import '../../features/pdf_tools/data/overlay_renderer.dart';
import '../../features/pdf_tools/data/pdf_editor.dart';
import '../../features/pdf_tools/data/pdf_tools_repository_impl.dart';
import '../../features/pdf_tools/domain/pdf_tools_repository.dart';
import '../../features/pdf_tools/presentation/bloc/pdf_tool_bloc.dart';
import '../../features/scanner/data/document_scanner_service.dart';
import '../../features/scanner/data/page_renderer.dart';
import '../../features/scanner/data/page_repository_impl.dart';
import '../../features/scanner/data/pdf_builder.dart';
import '../../features/scanner/domain/page_repository.dart';
import '../../features/scanner/presentation/bloc/page_capture_bloc.dart';
import '../../features/search/data/search_repository_impl.dart';
import '../../features/search/domain/search_repository.dart';
import '../../features/search/presentation/bloc/search_bloc.dart';
import '../../features/settings/data/settings_repository_impl.dart';
import '../../features/settings/domain/settings_repository.dart';
import '../../features/settings/presentation/bloc/settings_bloc.dart';
import '../../features/viewer/data/text_file_reader.dart';
import '../../features/viewer/data/viewer_repository_impl.dart';
import '../../features/viewer/domain/viewer_repository.dart';
import '../../features/viewer/presentation/bloc/text_viewer_bloc.dart';
import '../../features/viewer/presentation/bloc/viewer_bloc.dart';
import '../../features/storage/data/storage_repository_impl.dart';
import '../../features/storage/domain/storage_repository.dart';
import '../../features/storage/presentation/bloc/storage_bloc.dart';
import '../../features/vault/data/vault_items_repository_impl.dart';
import '../../features/vault/data/vault_security_repository_impl.dart';
import '../../features/vault/domain/vault_repository.dart';
import '../../features/vault/presentation/bloc/vault_gate_bloc.dart';
import '../../features/vault/presentation/bloc/vault_items_bloc.dart';
import '../../features/vault/presentation/bloc/vault_viewer_bloc.dart';
import '../ads/ad_service.dart';
import '../database/app_database.dart';
import '../errors/error_mapper.dart';
import '../security/biometric_key_store.dart';
import '../security/secure_window.dart';
import '../security/vault_crypto.dart';
import '../security/vault_session.dart';
import '../services/app_logger.dart';
import '../services/app_storage_service.dart';
import '../services/disk_space.dart';
import '../services/thumbnail_cache.dart';
import '../services/external_file_services.dart';
import '../services/preferences_service.dart';

/// The app-wide service locator.
final GetIt getIt = GetIt.instance;

/// Registers every dependency. Arguments replace platform services in tests.
///
/// Only repositories and BLoCs touch the database; widgets get BLoCs from
/// the router or the app root.
Future<void> configureDependencies(
  GetIt getIt, {
  AppDatabase? database,
  PreferencesStore? preferences,
  StorageDirectories? directories,
  BackupExclusion? backupExclusion,
  AppLogger? logger,
  FilePickerService? filePicker,
  ShareService? shareService,
  ExternalAppLauncher? appLauncher,
  PrintService? printService,
  DocumentScannerService? documentScanner,
  PageRenderer? pageRenderer,
  OcrEngine? ocrEngine,
  PdfPageReader? pdfPageReader,
  TextPdfWriter? textPdfWriter,
  SecureWindow? secureWindow,
  BiometricKeyStore? biometricKeyStore,
  VaultCrypto? vaultCrypto,
  KdfParams vaultKdf = KdfParams.standard,
  VaultSession? vaultSession,
  BackupDestination? backupDestination,
  DiskSpace? diskSpace,
  AdService? adService,
  PdfEditor? pdfEditor,
  OverlayRenderer? overlayRenderer,
  ThumbnailRenderer? thumbnailRenderer,
}) async {
  // Core services.
  final appLogger = logger ?? AppLogger();
  getIt
    ..registerSingleton<AppLogger>(appLogger)
    ..registerSingleton<ErrorMapper>(ErrorMapper(appLogger));

  // Banner ads (Google AdMob). Never shown on screens with document content.
  getIt.registerSingleton<AdService>(adService ?? AdMobService(appLogger));

  final prefs = preferences ?? await SharedPreferencesStore.create();
  getIt.registerSingleton<PreferencesStore>(prefs);

  final storageDirectories = directories ?? const PlatformStorageDirectories();
  final storage = AppStorageService(
    directories: storageDirectories,
    backupExclusion: backupExclusion ?? const PlatformBackupExclusion(),
    logger: appLogger,
  );
  await storage.init();
  getIt.registerSingleton<AppStorageService>(storage);

  // Library thumbnails, in the cache folder (not backed up, never vault).
  final cacheBase = await storageDirectories.cacheBase();
  getIt.registerSingleton<ThumbnailCache>(
    ThumbnailCache(
      Directory(p.join(cacheBase.path, 'thumbnails')),
      thumbnailRenderer ?? const EngineThumbnailRenderer(),
      appLogger,
    ),
  );

  getIt.registerLazySingleton<AppDatabase>(
    () => database ?? AppDatabase.open(),
    dispose: (db) => db.close(),
  );

  // Platform services.
  getIt
    ..registerSingleton<FilePickerService>(
      filePicker ?? const PlatformFilePickerService(),
    )
    ..registerSingleton<ShareService>(
      shareService ?? const PlatformShareService(),
    )
    ..registerSingleton<ExternalAppLauncher>(
      appLauncher ?? const PlatformExternalAppLauncher(),
    )
    ..registerSingleton<PrintService>(
      printService ?? const PlatformPrintService(),
    )
    ..registerSingleton<DocumentScannerService>(
      documentScanner ?? const PlatformDocumentScannerService(),
    )
    ..registerSingleton<PageRenderer>(
      pageRenderer ?? const EnginePageRenderer(),
    )
    ..registerSingleton<PdfBuilder>(const ImagePdfBuilder())
    ..registerSingleton<FilesViewPreferences>(FilesViewPreferences(prefs))
    ..registerLazySingleton<OcrEngine>(
      () =>
          ocrEngine ??
          PlatformOcrEngine(TessdataInstaller(storageDirectories.databaseBase)),
    )
    ..registerSingleton<PdfPageReader>(
      pdfPageReader ?? const PdfiumPageReader(),
    )
    ..registerLazySingleton<TextPdfWriter>(
      () => textPdfWriter ?? FlutterTextPdfWriter(),
    )
    ..registerSingleton<OcrPreferences>(OcrPreferences(prefs));

  // Vault security. The session holds the data key only while unlocked.
  final window = secureWindow ?? PlatformSecureWindow();
  getIt
    ..registerSingleton<SecureWindow>(window)
    ..registerSingleton<BiometricKeyStore>(
      biometricKeyStore ?? PlatformBiometricKeyStore(window),
    )
    ..registerLazySingleton<VaultCrypto>(
      // AES-GCM through CryptoKit (iOS) and javax.crypto (Android), with a
      // pure-Dart background-isolate fallback.
      () => vaultCrypto ?? VaultCrypto(aes: FlutterAesGcm.with256bits()),
    )
    ..registerSingleton<BackupDestination>(
      backupDestination ?? const PlatformBackupDestination(),
    )
    ..registerSingleton<DiskSpace>(diskSpace ?? const PlatformDiskSpace())
    ..registerSingleton<VaultSession>(
      vaultSession ?? VaultSession(),
      dispose: (session) => session.dispose(),
    );

  // Repositories.
  getIt
    ..registerLazySingleton<FileRepository>(
      () => FileRepositoryImpl(
        getIt(),
        getIt(),
        getIt(),
        getIt(),
        thumbnails: getIt(),
      ),
    )
    ..registerLazySingleton<SettingsRepository>(
      () => SettingsRepositoryImpl(getIt(), getIt()),
    )
    ..registerLazySingleton<HomeRepository>(
      () => HomeRepositoryImpl(getIt(), getIt(), getIt()),
    )
    ..registerLazySingleton<ViewerRepository>(
      () => ViewerRepositoryImpl(getIt(), getIt(), getIt(), getIt()),
    )
    ..registerLazySingleton<PageRepository>(
      () => PageRepositoryImpl(
        files: getIt(),
        storage: getIt(),
        scanner: getIt(),
        picker: getIt(),
        renderer: getIt(),
        pdfBuilder: getIt(),
        errors: getIt(),
        logger: getIt(),
      ),
    )
    ..registerLazySingleton<SearchRepository>(
      () => SearchRepositoryImpl(getIt(), getIt(), getIt()),
    )
    ..registerLazySingleton<OcrRepository>(
      () => OcrRepositoryImpl(
        db: getIt(),
        storage: getIt(),
        files: getIt(),
        engine: getIt(),
        pdfReader: getIt(),
        pdfWriter: getIt(),
        renderer: getIt(),
        errors: getIt(),
        logger: getIt(),
      ),
    )
    ..registerLazySingleton<VaultSecurityRepository>(
      () => VaultSecurityRepositoryImpl(
        db: getIt(),
        storage: getIt(),
        crypto: getIt(),
        session: getIt(),
        biometrics: getIt(),
        errors: getIt(),
        logger: getIt(),
        kdf: vaultKdf,
      ),
    )
    ..registerLazySingleton<PdfToolsRepository>(
      () => PdfToolsRepositoryImpl(
        getIt(),
        getIt(),
        getIt(),
        pdfEditor ?? const PdfiumEditor(),
        overlayRenderer ?? const FlutterOverlayRenderer(),
        getIt(),
        getIt(),
        getIt(),
        getIt(),
      ),
    )
    ..registerLazySingleton<StorageRepository>(
      () => StorageRepositoryImpl(getIt(), getIt(), getIt()),
    )
    ..registerLazySingleton<BackupRepository>(
      () => BackupRepositoryImpl(
        db: getIt(),
        storage: getIt(),
        archiver: const BackupArchiver(),
        destination: getIt(),
        picker: getIt(),
        disk: getIt(),
        preferences: getIt(),
        errors: getIt(),
        logger: getIt(),
      ),
    )
    ..registerLazySingleton<VaultItemsRepository>(
      () => VaultItemsRepositoryImpl(
        db: getIt(),
        storage: getIt(),
        crypto: getIt(),
        session: getIt(),
        files: getIt(),
        picker: getIt(),
        errors: getIt(),
        logger: getIt(),
      ),
    );

  // BLoCs. Screen BLoCs are factories (one per screen, closed by
  // BlocProvider). SettingsBloc and FileOperationsBloc live for the whole
  // session.
  getIt
    ..registerLazySingleton<FileOperationsBloc>(
      () => FileOperationsBloc(
        repository: getIt(),
        picker: getIt(),
        share: getIt(),
        launcher: getIt(),
        logger: getIt(),
      ),
      dispose: (bloc) => bloc.close(),
    )
    ..registerLazySingleton<SettingsBloc>(
      () => SettingsBloc(getIt())..add(const SettingsStarted()),
      dispose: (bloc) => bloc.close(),
    )
    ..registerFactory<HomeBloc>(() => HomeBloc(getIt()))
    ..registerFactory<PageCaptureBloc>(() => PageCaptureBloc(getIt()))
    ..registerFactory<SearchBloc>(() => SearchBloc(getIt()))
    ..registerFactoryParam<ViewerBloc, int, int?>(
      (documentId, page) => ViewerBloc(
        documentId: documentId,
        requestedPage: page,
        repository: getIt(),
        printer: getIt(),
        logger: getIt(),
      ),
    )
    ..registerFactoryParam<OcrBloc, OcrSource, void>(
      (source, _) => OcrBloc(
        source: source,
        repository: getIt(),
        preferences: getIt(),
        logger: getIt(),
      ),
    )
    ..registerFactory<BackupBloc>(() => BackupBloc(getIt()))
    ..registerFactory<PdfToolBloc>(() => PdfToolBloc(getIt()))
    ..registerFactory<StorageBloc>(() => StorageBloc(getIt()))
    ..registerFactory<VaultGateBloc>(() => VaultGateBloc(getIt()))
    ..registerFactory<VaultItemsBloc>(
      () => VaultItemsBloc(repository: getIt(), share: getIt()),
    )
    ..registerFactoryParam<VaultViewerBloc, int, void>(
      (itemId, _) =>
          VaultViewerBloc(itemId: itemId, items: getIt(), security: getIt()),
    )
    ..registerFactoryParam<TextViewerBloc, File, void>(
      (file, _) =>
          TextViewerBloc(reader: TextFileReader(file), logger: getIt()),
    );
}
