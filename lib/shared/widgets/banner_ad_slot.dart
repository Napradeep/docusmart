import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/ads/ad_service.dart';
import '../../core/di/injection.dart';
import '../../core/theme/app_theme.dart';
import '../ads/banner_ad_cubit.dart';
import '../extensions/context_extensions.dart';
import 'motion.dart';

/// A banner ad pinned at the bottom of a screen. Takes no space until an ad
/// has loaded, and none at all when no ad is available.
class BannerAdSlot extends StatelessWidget {
  const BannerAdSlot({super.key, required this.placement});

  final AdPlacement placement;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => BannerAdCubit(getIt<AdService>(), placement),
      child: const _BannerAdView(),
    );
  }
}

class _BannerAdView extends StatelessWidget {
  const _BannerAdView();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth.truncate()
            : 0;
        final cubit = context.read<BannerAdCubit>();
        // Loading changes state, so start it after this frame.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => cubit.load(width: width),
        );
        return BlocBuilder<BannerAdCubit, BannerAdState>(
          builder: (context, state) {
            final banner = state.banner;
            return AnimatedSize(
              duration: reduceMotion(context)
                  ? Duration.zero
                  : AppMotion.medium,
              curve: AppMotion.enter,
              alignment: Alignment.topCenter,
              child: banner == null
                  ? const SizedBox(width: double.infinity)
                  : Semantics(
                      label: 'Advertisement',
                      container: true,
                      child: ColoredBox(
                        color: context.colors.surfaceContainerLow,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.xs,
                          ),
                          // heightFactor keeps the slot as tall as the ad.
                          child: Center(
                            heightFactor: 1,
                            child: SizedBox(
                              width: banner.width,
                              height: banner.height,
                              child: banner.build(),
                            ),
                          ),
                        ),
                      ),
                    ),
            );
          },
        );
      },
    );
  }
}
