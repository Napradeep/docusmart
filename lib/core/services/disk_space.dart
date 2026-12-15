import 'dart:io';

import 'package:flutter/services.dart';

/// Free and total space on the device: free space stops a backup or
/// restore early instead of failing halfway; both are shown in Storage.
abstract interface class DiskSpace {
  /// Bytes available to the app, or null when unknown.
  Future<int?> freeBytes();

  /// Total size of the device storage, or null when unknown.
  Future<int?> totalBytes();
}

class PlatformDiskSpace implements DiskSpace {
  const PlatformDiskSpace();

  static const MethodChannel _channel = MethodChannel('docusmart/disk');

  @override
  Future<int?> freeBytes() => _call('freeBytes');

  @override
  Future<int?> totalBytes() => _call('totalBytes');

  Future<int?> _call(String method) async {
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    try {
      return await _channel.invokeMethod<int>(method);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
