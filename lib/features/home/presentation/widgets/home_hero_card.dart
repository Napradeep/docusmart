import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import 'home_glow.dart';
import 'home_search_entry.dart';

class HomeHeroCard extends StatelessWidget {
  const HomeHeroCard({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.theme.brightness == Brightness.dark;
    final onHero = palette.onHero;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        gradient: LinearGradient(
          colors: palette.hero,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: palette.hero.first.withValues(alpha: 0.28),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Stack(
          children: [
            // Soft decorative circles.
            Positioned(
              top: -48,
              right: -32,
              child: HomeGlow(size: 160, color: onHero.withValues(alpha: 0.10)),
            ),
            Positioned(
              bottom: -60,
              right: 56,
              child: HomeGlow(size: 120, color: onHero.withValues(alpha: 0.07)),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Welcome',
                    style: context.textTheme.headlineSmall?.copyWith(
                      color: onHero,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    AppConstants.tagline,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: onHero.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  const HomeSearchEntry(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
