import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/services/app_logger.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Last-resort handlers: log the error type safely, never its message.
  final logger = AppLogger();
  FlutterError.onError = (details) {
    // The full report can include file paths: show it in debug only.
    if (kDebugMode) FlutterError.presentError(details);
    logger.error(
      'Unhandled Flutter error',
      error: details.exception,
      stackTrace: details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (error, stackTrace) {
    logger.error('Unhandled error', error: error, stackTrace: stackTrace);
    return true;
  };

  runApp(const AppBootstrap());
}
