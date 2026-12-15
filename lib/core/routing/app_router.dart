import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import '../../features/backup/presentation/backup_screen.dart';
import '../../features/backup/presentation/bloc/backup_bloc.dart';
import '../../features/files/data/files_view_preferences.dart';
import '../../features/files/domain/file_repository.dart';
import '../../features/files/presentation/bloc/document_details_bloc.dart';
import '../../features/files/presentation/bloc/files_bloc.dart';
import '../../features/files/presentation/bloc/folder_picker_bloc.dart';
import '../../features/files/presentation/bloc/recycle_bin_bloc.dart';
import '../../features/files/presentation/document_details_screen.dart';
import '../../features/files/presentation/files_screen.dart';
import '../../features/files/presentation/folder_picker_screen.dart';
import '../../features/files/presentation/recycle_bin_screen.dart';
import '../../features/home/presentation/bloc/home_bloc.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/pdf_tools/domain/pdf_tool_models.dart';
import '../../features/pdf_tools/presentation/bloc/pdf_tool_bloc.dart';
import '../../features/pdf_tools/presentation/pdf_tool_screen.dart';
import '../../features/scanner/presentation/bloc/page_capture_bloc.dart';
import '../../features/scanner/presentation/bloc/page_editor_bloc.dart';
import '../../features/scanner/presentation/page_editor_screen.dart';
import '../../features/scanner/presentation/scanner_screen.dart';
import '../../features/scanner/presentation/widgets/page_capture_listener.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/storage/presentation/bloc/storage_bloc.dart';
import '../../features/storage/presentation/storage_screen.dart';
import '../../features/tools/presentation/tools_screen.dart';
import '../../features/ocr/domain/ocr_models.dart';
import '../../features/ocr/presentation/bloc/ocr_bloc.dart';
import '../../features/ocr/presentation/ocr_screen.dart';
import '../../features/search/presentation/bloc/search_bloc.dart';
import '../../features/search/presentation/search_screen.dart';
import '../../features/viewer/presentation/bloc/text_viewer_bloc.dart';
import '../../features/viewer/presentation/bloc/viewer_bloc.dart';
import '../../features/viewer/presentation/viewer_screen.dart';
import '../../features/vault/domain/vault_models.dart';
import '../../features/vault/presentation/bloc/vault_gate_bloc.dart';
import '../../features/vault/presentation/bloc/vault_items_bloc.dart';
import '../../features/vault/presentation/bloc/vault_viewer_bloc.dart';
import '../../features/vault/presentation/vault_item_screen.dart';
import '../../features/vault/presentation/vault_screen.dart';
import '../../features/vault/presentation/widgets/secure_area.dart';
import '../../shared/widgets/app_shell.dart';
import '../../shared/widgets/state_views.dart';
import 'app_routes.dart';

/// Builds the app router. Screens get their BLoCs here so widgets never
/// create repositories themselves.
GoRouter createAppRouter(GetIt getIt) {
  Widget filesPage(int? folderId) => BlocProvider(
    create: (_) => FilesBloc(
      folderId: folderId,
      repository: getIt<FileRepository>(),
      preferences: getIt<FilesViewPreferences>(),
    )..add(const FilesStarted()),
    child: const FilesScreen(),
  );

  return GoRouter(
    initialLocation: AppRoutes.home,
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(),
      body: ErrorStateView(
        title: 'Page not found',
        message: 'This page does not exist.',
        onRetry: () => context.go(AppRoutes.home),
      ),
    ),
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => MultiBlocProvider(
                  providers: [
                    BlocProvider(
                      create: (_) =>
                          getIt<HomeBloc>()..add(const HomeLoadRequested()),
                    ),
                    BlocProvider(create: (_) => getIt<PageCaptureBloc>()),
                  ],
                  child: const HomeScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.files,
                builder: (context, state) => filesPage(null),
                routes: [
                  GoRoute(
                    path: 'folder/:folderId',
                    // An invalid id loads as "folder not found".
                    builder: (context, state) => filesPage(
                      int.tryParse(state.pathParameters['folderId'] ?? '') ??
                          -1,
                    ),
                  ),
                  GoRoute(
                    path: 'recycle-bin',
                    builder: (context, state) => BlocProvider(
                      create: (_) =>
                          RecycleBinBloc(getIt())
                            ..add(const RecycleBinStarted()),
                      child: const RecycleBinScreen(),
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.scanner,
                builder: (context, state) => BlocProvider(
                  create: (_) => getIt<PageCaptureBloc>(),
                  child: const ScannerScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.tools,
                builder: (context, state) => BlocProvider(
                  create: (_) => getIt<PageCaptureBloc>(),
                  child: const ToolsScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (context, state) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
      // Full-screen routes above the bottom navigation.
      GoRoute(
        path: '/document/:documentId',
        builder: (context, state) => BlocProvider(
          create: (_) => DocumentDetailsBloc(
            documentId:
                int.tryParse(state.pathParameters['documentId'] ?? '') ?? -1,
            repository: getIt(),
          )..add(const DocumentDetailsStarted()),
          child: const DocumentDetailsScreen(),
        ),
      ),
      GoRoute(
        path: '/viewer/:documentId',
        builder: (context, state) => BlocProvider(
          create: (_) => getIt<ViewerBloc>(
            param1:
                int.tryParse(state.pathParameters['documentId'] ?? '') ?? -1,
            param2: int.tryParse(state.uri.queryParameters['page'] ?? ''),
          )..add(const ViewerStarted()),
          child: ViewerScreen(
            textViewerBloc: (file) => getIt<TextViewerBloc>(param1: file),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.pageEditor,
        builder: (context, state) {
          final request = state.extra;
          // The pages live in temporary files; without them (for example
          // after the system restored the app) there is nothing to edit.
          if (request is! PageEditorRequest) {
            return Scaffold(
              appBar: AppBar(),
              body: ErrorStateView(
                title: 'Pages not available',
                message: 'Start a new scan from the Scanner tab.',
                onRetry: () => context.go(AppRoutes.scanner),
              ),
            );
          }
          return BlocProvider(
            create: (_) => PageEditorBloc(
              workflow: request.workflow,
              initialPaths: request.paths,
              repository: getIt(),
            ),
            child: const PageEditorScreen(),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.search,
        builder: (context, state) => BlocProvider(
          create: (_) => getIt<SearchBloc>()..add(const SearchStarted()),
          child: const SearchScreen(),
        ),
      ),
      GoRoute(
        path: AppRoutes.ocrImages,
        builder: (context, state) {
          final source = state.extra;
          // The images are temporary files; without them (for example after
          // the system restored the app) there is nothing to recognise.
          if (source is! OcrImagesSource) {
            return Scaffold(
              appBar: AppBar(),
              body: ErrorStateView(
                title: 'Images not available',
                message: 'Start again from the Tools tab.',
                onRetry: () => context.go(AppRoutes.tools),
              ),
            );
          }
          return BlocProvider(
            create: (_) =>
                getIt<OcrBloc>(param1: source)..add(const OcrStarted()),
            child: const OcrScreen(),
          );
        },
      ),
      GoRoute(
        path: '/ocr/document/:documentId',
        builder: (context, state) => BlocProvider(
          create: (_) => getIt<OcrBloc>(
            param1: OcrDocumentSource(
              int.tryParse(state.pathParameters['documentId'] ?? '') ?? -1,
            ),
          )..add(const OcrStarted()),
          child: const OcrScreen(),
        ),
      ),
      GoRoute(
        path: AppRoutes.storage,
        builder: (context, state) => BlocProvider(
          create: (_) =>
              getIt<StorageBloc>()..add(const StorageLoadRequested()),
          child: const StorageScreen(),
        ),
      ),
      GoRoute(
        path: '/pdf-tools/:tool',
        builder: (context, state) {
          final tool = PdfTool.fromSlug(state.pathParameters['tool']);
          if (tool == null) {
            return const Scaffold(
              body: ErrorStateView(
                title: 'Tool not found',
                message: 'This tool is not available.',
              ),
            );
          }
          return BlocProvider(
            create: (_) =>
                getIt<PdfToolBloc>()
                  ..add(PdfToolStarted(wordFiles: tool.usesWordFiles)),
            child: PdfToolScreen(tool: tool),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.backup,
        builder: (context, state) => BlocProvider(
          create: (_) => getIt<BackupBloc>()..add(const BackupStarted()),
          child: const BackupScreen(),
        ),
      ),
      GoRoute(
        path: AppRoutes.vault,
        builder: (context, state) {
          final extra = state.extra;
          return BlocProvider(
            create: (_) =>
                getIt<VaultGateBloc>()..add(const VaultGateStarted()),
            child: Builder(
              builder: (context) => SecureArea(
                secureWindow: getIt(),
                onActivity: () =>
                    context.read<VaultGateBloc>().add(const VaultActivity()),
                child: VaultScreen(
                  itemsBloc: () => getIt<VaultItemsBloc>(),
                  moveRequest: extra is VaultMoveRequest ? extra : null,
                ),
              ),
            ),
          );
        },
      ),
      GoRoute(
        // Top-level, not nested, so pushing it never rebuilds the vault page.
        path: '/vault/item/:itemId',
        builder: (context, state) => BlocProvider(
          create: (_) => getIt<VaultViewerBloc>(
            param1: int.tryParse(state.pathParameters['itemId'] ?? '') ?? -1,
          )..add(const VaultViewerStarted()),
          child: Builder(
            builder: (context) => SecureArea(
              secureWindow: getIt(),
              onActivity: () => context.read<VaultViewerBloc>().add(
                const VaultViewerActivity(),
              ),
              child: const VaultItemScreen(),
            ),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.folderPicker,
        pageBuilder: (context, state) {
          final extra = state.extra;
          final request = extra is FolderPickerRequest
              ? extra
              : const FolderPickerRequest(
                  title: 'Choose a folder',
                  actionLabel: 'Choose',
                );
          return MaterialPage(
            key: state.pageKey,
            fullscreenDialog: true,
            child: BlocProvider(
              create: (_) =>
                  FolderPickerBloc(getIt())
                    ..add(FolderPickerOpened(request.initialFolderId)),
              child: FolderPickerScreen(request: request),
            ),
          );
        },
      ),
    ],
  );
}
