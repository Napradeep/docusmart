import 'package:flutter/material.dart';

import 'widgets/home_content.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/ads/ad_service.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_logo.dart';
import '../../../shared/widgets/banner_ad_slot.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/state_views.dart';
import '../../scanner/presentation/widgets/page_capture_listener.dart';
import 'bloc/home_bloc.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PageCaptureListener(
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: AppSpacing.lg,
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppLogo(size: 32),
              SizedBox(width: AppSpacing.md),
              Text(AppConstants.appName),
            ],
          ),
        ),
        bottomNavigationBar: const BannerAdSlot(placement: AdPlacement.home),
        body: BlocConsumer<HomeBloc, HomeState>(
          listenWhen: (previous, current) =>
              current.status == HomeStatus.success &&
              current.failure != null &&
              previous.failure != current.failure,
          listener: (context, state) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(state.failure!.message)));
          },
          builder: (context, state) {
            return FadeThroughSwitcher(
              child: KeyedSubtree(
                key: ValueKey(state.status),
                child: switch (state.status) {
                  HomeStatus.initial || HomeStatus.loading => const LoadingView(
                    label: 'Loading library…',
                  ),
                  HomeStatus.failure => ErrorStateView(
                    message:
                        state.failure?.message ??
                        'Could not load your library.',
                    onRetry: () =>
                        context.read<HomeBloc>().add(const HomeLoadRequested()),
                  ),
                  HomeStatus.success => HomeContent(
                    dashboard: state.dashboard!,
                  ),
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
