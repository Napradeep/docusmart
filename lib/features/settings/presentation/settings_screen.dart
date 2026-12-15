import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ads/ad_service.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/di/injection.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/ads/ad_privacy_cubit.dart';
import '../../../shared/extensions/context_extensions.dart';
import '../../../shared/widgets/app_logo.dart';
import '../../../shared/widgets/motion.dart';
import '../domain/app_theme_mode.dart';
import 'bloc/settings_bloc.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<SettingsBloc, SettingsState>(
      listenWhen: (previous, current) =>
          current.failure != null && previous.failure != current.failure,
      listener: (context, state) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(state.failure!.message)));
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.xxl,
          ),
          children: const [
            FadeSlideIn(child: _ProfileHeader()),
            FadeSlideIn(
              index: 1,
              child: _SettingsGroup(
                title: 'Appearance',
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: _ThemePicker(),
                ),
              ),
            ),
            FadeSlideIn(index: 2, child: _DataGroup()),
            FadeSlideIn(index: 3, child: _PrivacyGroup()),
            FadeSlideIn(index: 4, child: _AboutGroup()),
            SizedBox(height: AppSpacing.xl),
            FadeSlideIn(index: 5, child: _Footer()),
          ],
        ),
      ),
    );
  }
}

/// Gradient card with the logo, name, tagline and version.
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final onHero = palette.onHero;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        gradient: LinearGradient(
          colors: palette.hero,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Stack(
          children: [
            Positioned(
              top: -40,
              right: -30,
              child: _Circle(size: 140, color: onHero.withValues(alpha: 0.10)),
            ),
            Positioned(
              bottom: -50,
              left: -20,
              child: _Circle(size: 110, color: onHero.withValues(alpha: 0.06)),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const AppLogo(size: 64),
                  ),
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppConstants.appName,
                          style: context.textTheme.titleLarge?.copyWith(
                            color: onHero,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppConstants.tagline,
                          style: context.textTheme.bodyMedium?.copyWith(
                            color: onHero.withValues(alpha: 0.85),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            _HeroChip(
                              icon: Icons.verified_rounded,
                              label: 'Version ${AppConstants.version}',
                              color: onHero,
                            ),
                            _HeroChip(
                              icon: Icons.phone_iphone_rounded,
                              label: 'On-device',
                              color: onHero,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs + 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                label,
                style: context.textTheme.labelMedium?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

/// A titled, rounded group of settings.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            AppSpacing.xl,
            AppSpacing.xs,
            AppSpacing.sm,
          ),
          child: Text(
            title.toUpperCase(),
            style: context.textTheme.labelMedium?.copyWith(
              color: context.colors.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
        ),
        Card(child: child),
      ],
    );
  }
}

/// Rows in a group, separated by inset dividers.
class _TileList extends StatelessWidget {
  const _TileList(this.tiles);

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const Divider(indent: AppSpacing.lg + 40 + AppSpacing.lg),
          tiles[i],
        ],
      ],
    );
  }
}

/// One row: a coloured icon badge, title, optional subtitle and trailing.
class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.accent,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md + 2,
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: context.palette.tint(accent, context.theme.brightness),
                borderRadius: BorderRadius.circular(AppRadius.sm + 2),
              ),
              child: Icon(icon, color: accent, size: 22),
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: context.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppSpacing.sm),
              trailing!,
            ] else if (onTap != null) ...[
              const SizedBox(width: AppSpacing.sm),
              Icon(
                Icons.chevron_right_rounded,
                color: context.colors.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Three preview cards: System, Light and Dark.
class _ThemePicker extends StatelessWidget {
  const _ThemePicker();

  @override
  Widget build(BuildContext context) {
    final mode = context.select((SettingsBloc bloc) => bloc.state.themeMode);
    const options = [
      (AppThemeMode.system, 'System', Icons.brightness_auto_rounded),
      (AppThemeMode.light, 'Light', Icons.light_mode_rounded),
      (AppThemeMode.dark, 'Dark', Icons.dark_mode_rounded),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (value, label, icon)) in options.indexed) ...[
          if (i > 0) const SizedBox(width: AppSpacing.md),
          Expanded(
            child: _ThemeOption(
              mode: value,
              label: label,
              icon: icon,
              selected: mode == value,
              onTap: () =>
                  context.read<SettingsBloc>().add(ThemeModeChanged(value)),
            ),
          ),
        ],
      ],
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.mode,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final AppThemeMode mode;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label theme',
      child: PressableScale(
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Column(
            children: [
              AnimatedContainer(
                duration: AppMotion.medium,
                curve: AppMotion.enter,
                height: 92,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                    color: selected ? colors.primary : colors.outlineVariant,
                    width: selected ? 2.5 : 1,
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.md - 3),
                        child: _ThemePreview(mode: mode),
                      ),
                    ),
                    Positioned(
                      right: 6,
                      top: 6,
                      child: AnimatedScale(
                        scale: selected ? 1 : 0,
                        duration: AppMotion.medium,
                        curve: Curves.easeOutBack,
                        child: CircleAvatar(
                          radius: 10,
                          backgroundColor: colors.primary,
                          child: Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: colors.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: selected ? colors.primary : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.labelLarge?.copyWith(
                        color: selected ? colors.primary : colors.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tiny drawing of the app in light or dark, or both for System.
class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.mode});

  final AppThemeMode mode;

  @override
  Widget build(BuildContext context) {
    final light = AppTheme.light.colorScheme;
    final dark = AppTheme.dark.colorScheme;
    return switch (mode) {
      AppThemeMode.light => _MiniScreen(scheme: light),
      AppThemeMode.dark => _MiniScreen(scheme: dark),
      AppThemeMode.system => Row(
        children: [
          Expanded(child: _MiniScreen(scheme: light)),
          Expanded(child: _MiniScreen(scheme: dark)),
        ],
      ),
    };
  }
}

class _MiniScreen extends StatelessWidget {
  const _MiniScreen({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    Widget bar(double widthFactor, Color color, {double height = 6}) =>
        FractionallySizedBox(
          widthFactor: widthFactor,
          alignment: Alignment.centerLeft,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(height / 2),
            ),
          ),
        );
    return ColoredBox(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bar(1, scheme.primary, height: 18),
            const SizedBox(height: 6),
            bar(0.8, scheme.surfaceContainerHighest),
            const SizedBox(height: 4),
            bar(0.55, scheme.surfaceContainerHighest),
            const Spacer(),
            bar(1, scheme.surfaceContainer, height: 10),
          ],
        ),
      ),
    );
  }
}

/// Shortcuts to the vault, backup and storage.
class _DataGroup extends StatelessWidget {
  const _DataGroup();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return _SettingsGroup(
      title: 'Your data',
      child: _TileList([
        _SettingsTile(
          icon: Icons.lock_rounded,
          accent: palette.green,
          title: 'Vault',
          subtitle: 'Private files behind a PIN',
          onTap: () => context.push(AppRoutes.vault),
        ),
        _SettingsTile(
          icon: Icons.backup_rounded,
          accent: palette.blue,
          title: 'Backup & restore',
          subtitle: 'Save everything to one file you keep',
          onTap: () => context.push(AppRoutes.backup),
        ),
        _SettingsTile(
          icon: Icons.pie_chart_rounded,
          accent: palette.amber,
          title: 'Storage',
          subtitle: 'Phone storage and what DocuSmart keeps',
          onTap: () => context.push(AppRoutes.storage),
        ),
      ]),
    );
  }
}

/// Privacy promise, ads notice and, where consent rules require it,
/// Google's ad privacy form.
class _PrivacyGroup extends StatelessWidget {
  const _PrivacyGroup();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return BlocProvider(
      create: (_) => AdPrivacyCubit(getIt<AdService>())..check(),
      child: BlocConsumer<AdPrivacyCubit, AdPrivacyState>(
        listenWhen: (previous, current) =>
            current.failureCount > previous.failureCount,
        listener: (context, state) => context.showMessage(
          'Ad privacy settings could not be opened. Check your internet '
          'connection and try again.',
          isError: true,
        ),
        builder: (context, state) {
          return _SettingsGroup(
            title: 'Privacy',
            child: _TileList([
              _SettingsTile(
                icon: Icons.shield_rounded,
                accent: palette.teal,
                title: 'Private by design',
                subtitle:
                    'Your documents stay on this device and are never '
                    'uploaded. DocuSmart has no account.',
              ),
              _SettingsTile(
                icon: Icons.campaign_rounded,
                accent: palette.amber,
                title: 'Ads',
                subtitle:
                    'Home and Tools show a banner ad from Google AdMob. '
                    'Google may use your device\'s advertising ID. Ads '
                    'never see your documents.',
              ),
              if (state.optionsRequired)
                _SettingsTile(
                  icon: Icons.privacy_tip_rounded,
                  accent: palette.violet,
                  title: 'Ad privacy choices',
                  subtitle: 'Change your ad consent',
                  trailing: state.busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                  onTap: state.busy
                      ? null
                      : () => context.read<AdPrivacyCubit>().openOptions(),
                ),
            ]),
          );
        },
      ),
    );
  }
}

class _AboutGroup extends StatelessWidget {
  const _AboutGroup();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return _SettingsGroup(
      title: 'About',
      child: _TileList([
        _SettingsTile(
          icon: Icons.info_rounded,
          accent: palette.blue,
          title: AppConstants.appFullName,
          subtitle: 'Version ${AppConstants.version}',
        ),
        _SettingsTile(
          icon: Icons.description_rounded,
          accent: palette.violet,
          title: 'Open-source licences',
          subtitle: 'Software DocuSmart is built with',
          onTap: () => showLicensePage(
            context: context,
            applicationName: AppConstants.appName,
            applicationVersion: AppConstants.version,
            applicationIcon: const Padding(
              padding: EdgeInsets.all(AppSpacing.sm),
              child: AppLogo(size: 56),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    final color = context.colors.onSurfaceVariant;
    return Column(
      children: [
        const Opacity(opacity: 0.8, child: AppLogo(size: 28)),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '${AppConstants.appName} ${AppConstants.version}',
          style: context.textTheme.labelMedium?.copyWith(color: color),
        ),
        Text(
          AppConstants.tagline,
          style: context.textTheme.bodySmall?.copyWith(color: color),
        ),
      ],
    );
  }
}
