import 'dart:io';

import 'package:flutter/services.dart';

/// Blocks screenshots and hides the app preview while sensitive screens are
/// shown: FLAG_SECURE on Android, a cover over the app-switcher snapshot on
/// iOS (see MainActivity.kt and SceneDelegate.swift).
abstract interface class SecureWindow {
  /// Calls nest: protection stays on until every [protect] is matched by
  /// a [release].
  Future<void> protect();

  Future<void> release();

  /// Android API level, or null on iOS.
  Future<int?> androidSdkInt();
}

class PlatformSecureWindow implements SecureWindow {
  PlatformSecureWindow();

  static const MethodChannel _channel = MethodChannel('docusmart/security');

  int _holders = 0;

  @override
  Future<void> protect() async {
    _holders++;
    if (_holders == 1) await _set(true);
  }

  @override
  Future<void> release() async {
    if (_holders == 0) return;
    _holders--;
    if (_holders == 0) await _set(false);
  }

  Future<void> _set(bool enabled) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await _channel.invokeMethod<bool>('setProtected', {'enabled': enabled});
    } on MissingPluginException {
      // Not available (for example in tests); nothing to protect.
    }
  }

  @override
  Future<int?> androidSdkInt() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<int>('sdkInt');
    } on MissingPluginException {
      return null;
    }
  }
}
