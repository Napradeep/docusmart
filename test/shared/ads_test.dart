import 'dart:async';

import 'package:docusmart/core/ads/ad_service.dart';
import 'package:docusmart/shared/ads/ad_privacy_cubit.dart';
import 'package:docusmart/shared/ads/banner_ad_cubit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAds implements AdService {
  final requests = <(AdPlacement, int)>[];
  Completer<BannerHandle?> next = Completer<BannerHandle?>();
  bool optionsRequired = false;
  bool showSucceeds = true;

  @override
  Future<bool> prepare() async => true;

  @override
  Future<BannerHandle?> loadBanner(
    AdPlacement placement, {
    required int width,
  }) {
    requests.add((placement, width));
    return next.future;
  }

  @override
  Future<bool> privacyOptionsRequired() async => optionsRequired;

  @override
  Future<bool> showPrivacyOptions() async => showSucceeds;
}

class _Banner {
  int disposed = 0;

  late final BannerHandle handle = BannerHandle(
    width: 320,
    height: 50,
    build: () => const SizedBox(),
    dispose: () => disposed++,
  );
}

void main() {
  group('BannerAdCubit', () {
    test('loads once per width and shows the banner', () async {
      final ads = _FakeAds();
      final cubit = BannerAdCubit(ads, AdPlacement.home);
      final banner = _Banner();

      final loading = cubit.load(width: 360);
      unawaited(cubit.load(width: 360));
      expect(cubit.state.status, BannerAdStatus.loading);
      ads.next.complete(banner.handle);
      await loading;

      expect(ads.requests, [(AdPlacement.home, 360)]);
      expect(cubit.state.status, BannerAdStatus.loaded);
      expect(cubit.state.banner, same(banner.handle));

      await cubit.close();
      expect(banner.disposed, 1);
    });

    test('no ad leaves the slot empty', () async {
      final ads = _FakeAds();
      final cubit = BannerAdCubit(ads, AdPlacement.tools);
      final loading = cubit.load(width: 400);
      ads.next.complete(null);
      await loading;

      expect(cubit.state.status, BannerAdStatus.unavailable);
      expect(cubit.state.banner, isNull);
      await cubit.close();
    });

    test('a banner arriving after close is freed', () async {
      final ads = _FakeAds();
      final cubit = BannerAdCubit(ads, AdPlacement.home);
      final banner = _Banner();
      final loading = cubit.load(width: 360);
      await cubit.close();
      ads.next.complete(banner.handle);
      await loading;

      expect(banner.disposed, 1);
    });

    test('a new width replaces and frees the old banner', () async {
      final ads = _FakeAds();
      final cubit = BannerAdCubit(ads, AdPlacement.home);
      final first = _Banner();
      final second = _Banner();

      var loading = cubit.load(width: 360);
      ads.next.complete(first.handle);
      await loading;
      ads.next = Completer<BannerHandle?>();
      loading = cubit.load(width: 700);
      expect(first.disposed, 1);
      ads.next.complete(second.handle);
      await loading;

      expect(cubit.state.banner, same(second.handle));
      await cubit.close();
      expect(second.disposed, 1);
    });

    test('ignores an empty width', () async {
      final ads = _FakeAds();
      final cubit = BannerAdCubit(ads, AdPlacement.home);
      await cubit.load(width: 0);
      expect(ads.requests, isEmpty);
      expect(cubit.state.status, BannerAdStatus.idle);
      await cubit.close();
    });
  });

  group('AdPrivacyCubit', () {
    test('shows the entry only when required', () async {
      final ads = _FakeAds()..optionsRequired = true;
      final cubit = AdPrivacyCubit(ads);
      await cubit.check();
      expect(cubit.state.optionsRequired, isTrue);
      await cubit.close();
    });

    test('counts failures to open the form', () async {
      final ads = _FakeAds()..showSucceeds = false;
      final cubit = AdPrivacyCubit(ads);
      await cubit.openOptions();
      expect(cubit.state.failureCount, 1);
      expect(cubit.state.busy, isFalse);

      ads.showSucceeds = true;
      await cubit.openOptions();
      expect(cubit.state.failureCount, 1);
      await cubit.close();
    });
  });

  test('DisabledAdService never serves ads', () async {
    const ads = DisabledAdService();
    expect(await ads.prepare(), isFalse);
    expect(await ads.loadBanner(AdPlacement.home, width: 360), isNull);
    expect(await ads.privacyOptionsRequired(), isFalse);
  });
}
