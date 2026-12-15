import 'package:bloc_test/bloc_test.dart';
import 'package:docusmart/core/constants/app_constants.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/features/settings/data/settings_repository_impl.dart';
import 'package:docusmart/features/settings/domain/app_theme_mode.dart';
import 'package:docusmart/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_helpers.dart';

void main() {
  late InMemoryPreferencesStore prefs;
  late SettingsRepositoryImpl repository;

  setUp(() {
    prefs = InMemoryPreferencesStore();
    repository = SettingsRepositoryImpl(prefs, ErrorMapper(silentLogger()));
  });

  group('SettingsRepositoryImpl', () {
    test('defaults to system and ignores unknown stored values', () {
      expect(repository.loadThemeMode(), AppThemeMode.system);
      prefs.values[PreferenceKeys.themeMode] = 'purple';
      expect(repository.loadThemeMode(), AppThemeMode.system);
    });

    test('saves and loads the theme mode', () async {
      await repository.saveThemeMode(AppThemeMode.dark);
      expect(prefs.values[PreferenceKeys.themeMode], 'dark');
      expect(repository.loadThemeMode(), AppThemeMode.dark);
    });
  });

  group('SettingsBloc', () {
    blocTest<SettingsBloc, SettingsState>(
      'loads the saved theme mode on start',
      setUp: () => prefs.values[PreferenceKeys.themeMode] = 'light',
      build: () => SettingsBloc(repository),
      act: (bloc) => bloc.add(const SettingsStarted()),
      expect: () => [const SettingsState(themeMode: AppThemeMode.light)],
    );

    blocTest<SettingsBloc, SettingsState>(
      'changes and persists the theme mode',
      build: () => SettingsBloc(repository),
      act: (bloc) => bloc.add(const ThemeModeChanged(AppThemeMode.dark)),
      expect: () => [const SettingsState(themeMode: AppThemeMode.dark)],
      verify: (_) => expect(prefs.values[PreferenceKeys.themeMode], 'dark'),
    );

    blocTest<SettingsBloc, SettingsState>(
      'ignores selecting the current mode',
      build: () => SettingsBloc(repository),
      act: (bloc) => bloc.add(const ThemeModeChanged(AppThemeMode.system)),
      expect: () => <SettingsState>[],
    );

    blocTest<SettingsBloc, SettingsState>(
      'rolls back and reports a failure when saving fails',
      setUp: () => prefs.failWrites = true,
      build: () => SettingsBloc(repository),
      act: (bloc) => bloc.add(const ThemeModeChanged(AppThemeMode.dark)),
      expect: () => [
        const SettingsState(themeMode: AppThemeMode.dark),
        isA<SettingsState>()
            .having((s) => s.themeMode, 'themeMode', AppThemeMode.system)
            .having((s) => s.failure, 'failure', isA<UnknownFailure>()),
      ],
    );
  });
}
