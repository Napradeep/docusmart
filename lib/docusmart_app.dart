import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'features/files/presentation/bloc/file_operations_bloc.dart';
import 'features/settings/domain/app_theme_mode.dart';
import 'features/settings/presentation/bloc/settings_bloc.dart';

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
