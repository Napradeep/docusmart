import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import 'core/constants/app_constants.dart';
import 'core/di/injection.dart';
import 'core/routing/app_router.dart';
import 'core/services/app_logger.dart';
import 'core/theme/app_theme.dart';
import 'features/files/presentation/bloc/file_operations_bloc.dart';
import 'features/settings/domain/app_theme_mode.dart';
import 'features/settings/presentation/bloc/settings_bloc.dart';
import 'shared/widgets/state_views.dart';

/// Initialises dependencies, then shows the app. While starting it shows a
/// loading screen; if start-up fails it shows an error with a retry button.
class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key, this.configure});

  /// Overrides dependency setup (used by tests).
  final Future<void> Function(GetIt getIt)? configure;

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  GoRouter? _router;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (_failed) setState(() => _failed = false);
    try {
      await getIt.reset();
      await (widget.configure?.call(getIt) ?? configureDependencies(getIt));
      if (!mounted) return;
      setState(() => _router = createAppRouter(getIt));
    } on Object catch (error, stackTrace) {
      AppLogger().error(
        'Start-up failed',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = _router;
    if (router != null) {
      return DocuSmartApp(
        router: router,
        settingsBloc: getIt<SettingsBloc>(),
        fileOperationsBloc: getIt<FileOperationsBloc>(),
      );
    }
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      home: Scaffold(
        body: _failed
            ? ErrorStateView(
                title: 'DocuSmart could not start',
                message:
                    'Your storage could not be prepared. Make sure the device '
                    'has free space, then try again.',
                onRetry: _start,
              )
            : const LoadingView(),
      ),
    );
  }
}

class DocuSmartApp extends StatelessWidget {
  const DocuSmartApp({
    super.key,
    required this.router,
    required this.settingsBloc,
    required this.fileOperationsBloc,
  });

  final GoRouter router;
  final SettingsBloc settingsBloc;
  final FileOperationsBloc fileOperationsBloc;

  /// Shows operation messages on whichever screen is visible.
  static final GlobalKey<ScaffoldMessengerState> messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: settingsBloc),
        BlocProvider.value(value: fileOperationsBloc),
      ],
      child: BlocSelector<SettingsBloc, SettingsState, AppThemeMode>(
        selector: (state) => state.themeMode,
        builder: (context, mode) => MaterialApp.router(
          title: AppConstants.appName,
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: messengerKey,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: switch (mode) {
            AppThemeMode.system => ThemeMode.system,
            AppThemeMode.light => ThemeMode.light,
            AppThemeMode.dark => ThemeMode.dark,
          },
          routerConfig: router,
          builder: (context, child) =>
              BlocListener<FileOperationsBloc, FileOperationsState>(
                listenWhen: (previous, current) =>
                    current.message != null &&
                    current.message != previous.message,
                listener: (context, state) {
                  final message = state.message!;
                  messengerKey.currentState
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(message.text),
                        backgroundColor: message.isError
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                    );
                },
                child: child ?? const SizedBox.shrink(),
              ),
        ),
      ),
    );
  }
}
