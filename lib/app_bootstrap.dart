import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import 'core/constants/app_constants.dart';
import 'core/di/injection.dart';
import 'core/routing/app_router.dart';
import 'core/services/app_logger.dart';
import 'core/theme/app_theme.dart';
import 'features/files/presentation/bloc/file_operations_bloc.dart';
import 'features/settings/presentation/bloc/settings_bloc.dart';
import 'shared/widgets/state_views.dart';
import 'shared/widgets/app_splash_view.dart';

import 'docusmart_app.dart';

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
            : const AppSplashView(),
      ),
    );
  }
}
