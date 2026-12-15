import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../services/app_logger.dart';

/// Where a banner is shown. Ads are never shown on screens with document
/// content (viewer, vault, scanner, OCR, backup).
enum AdPlacement { home, tools }

/// Ad unit IDs.
///
/// These are Google's public **test** IDs: they always serve test ads and
/// never earn money. Before publishing, replace them with the IDs from your
/// AdMob account, and replace the test App IDs in
/// `android/app/src/main/AndroidManifest.xml` (APPLICATION_ID) and
/// `ios/Runner/Info.plist` (GADApplicationIdentifier).
abstract final class AdUnitIds {
  static const String _androidTestBanner =
      'ca-app-pub-3940256099942544/9214589741';
  static const String _iosTestBanner = 'ca-app-pub-3940256099942544/2435281174';

  static const Map<AdPlacement, String> android = {
    AdPlacement.home: _androidTestBanner,
    AdPlacement.tools: _androidTestBanner,
  };

  static const Map<AdPlacement, String> ios = {
    AdPlacement.home: _iosTestBanner,
    AdPlacement.tools: _iosTestBanner,
  };

  /// The unit for [placement] on this platform, or null where ads are not
  /// supported.
  static String? banner(AdPlacement placement) {
    if (Platform.isAndroid) return android[placement];
    if (Platform.isIOS) return ios[placement];
    return null;
  }
}

/// A loaded banner, independent of the ads SDK so BLoCs and tests do not
/// depend on it.
class BannerHandle {
  const BannerHandle({
    required this.width,
    required this.height,
    required this.build,
    required this.dispose,
  });

  final double width;
  final double height;

  /// Builds the platform view that shows the banner. Call at most once
  /// per frame tree.
  final Widget Function() build;

  /// Frees the banner. Call exactly once.
  final void Function() dispose;
}

abstract interface class AdService {
  /// Asks for consent where the law requires it (once per launch) and
  /// starts the ads SDK. Completes with whether ads may be requested.
  Future<bool> prepare();

  /// Loads a banner for a slot [width] logical pixels wide, or returns null
  /// when no ad is available (offline, no consent, no fill, too narrow,
  /// unsupported platform).
  Future<BannerHandle?> loadBanner(AdPlacement placement, {required int width});

  /// Whether the user must be offered a way to change their ad consent.
  Future<bool> privacyOptionsRequired();

  /// Shows Google's ad privacy form. Completes with false when it could not
  /// be shown.
  Future<bool> showPrivacyOptions();
}

/// Never shows ads. Used by tests and on unsupported platforms.
class DisabledAdService implements AdService {
  const DisabledAdService();

  @override
  Future<bool> prepare() async => false;

  @override
  Future<BannerHandle?> loadBanner(
    AdPlacement placement, {
    required int width,
  }) async => null;

  @override
  Future<bool> privacyOptionsRequired() async => false;

  @override
  Future<bool> showPrivacyOptions() async => false;
}

/// Google AdMob with Google's User Messaging Platform for consent.
class AdMobService implements AdService {
  AdMobService(this._logger);

  final AppLogger _logger;
  Future<bool>? _ready;

  @override
  Future<bool> prepare() => _ready ??= _prepare();

  Future<bool> _prepare() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      await _updateConsentInfo();
      final formError = await _showConsentFormIfRequired();
      if (formError != null) {
        _logger.warning('Ad consent form unavailable (${formError.errorCode})');
      }
      // Google's guidance: check after the update even if it failed, so a
      // consent given on an earlier launch still counts when offline.
      if (!await ConsentInformation.instance.canRequestAds()) return false;
      await MobileAds.instance.initialize();
      return true;
    } on Object catch (error) {
      _logger.warning('Ads unavailable', error: error.runtimeType);
      return false;
    }
  }

  Future<void> _updateConsentInfo() {
    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () {
        if (!done.isCompleted) done.complete();
      },
      (error) {
        _logger.warning('Ad consent update failed (${error.errorCode})');
        if (!done.isCompleted) done.complete();
      },
    );
    return done.future;
  }

  Future<FormError?> _showConsentFormIfRequired() {
    final done = Completer<FormError?>();
    unawaited(
      ConsentForm.loadAndShowConsentFormIfRequired((error) {
        if (!done.isCompleted) done.complete(error);
      }).catchError((Object _) {
        if (!done.isCompleted) done.complete(null);
      }),
    );
    return done.future;
  }

  @override
  Future<BannerHandle?> loadBanner(
    AdPlacement placement, {
    required int width,
  }) async {
    final unitId = AdUnitIds.banner(placement);
    if (unitId == null || width <= 0 || !await prepare()) return null;
    try {
      // The standard 320 x 50 banner keeps the ad small on every phone.
      const size = AdSize.banner;
      if (width < size.width) return null;
      final loaded = Completer<BannerHandle?>();
      final ad = BannerAd(
        adUnitId: unitId,
        size: size,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (loaded.isCompleted) return;
            loaded.complete(
              BannerHandle(
                width: size.width.toDouble(),
                height: size.height.toDouble(),
                build: () => AdWidget(ad: ad as BannerAd),
                dispose: () => unawaited(ad.dispose()),
              ),
            );
          },
          onAdFailedToLoad: (ad, error) {
            _logger.info('No banner ad (${error.code})');
            unawaited(ad.dispose());
            if (!loaded.isCompleted) loaded.complete(null);
          },
        ),
      );
      await ad.load();
      return await loaded.future;
    } on Object catch (error) {
      _logger.warning('Banner ad failed', error: error.runtimeType);
      return null;
    }
  }

  @override
  Future<bool> privacyOptionsRequired() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      await prepare();
      final status = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();
      return status == PrivacyOptionsRequirementStatus.required;
    } on Object catch (error) {
      _logger.warning('Ad privacy status failed', error: error.runtimeType);
      return false;
    }
  }

  @override
  Future<bool> showPrivacyOptions() async {
    try {
      final done = Completer<bool>();
      await ConsentForm.showPrivacyOptionsForm((error) {
        if (!done.isCompleted) done.complete(error == null);
      });
      return await done.future;
    } on Object catch (error) {
      _logger.warning('Ad privacy form failed', error: error.runtimeType);
      return false;
    }
  }
}
