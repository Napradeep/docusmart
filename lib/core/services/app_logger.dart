import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

/// Central logger.
///
/// Privacy rule: callers pass only fixed developer messages. Errors are
/// logged by type only ([Object.runtimeType]), never by `toString()`, because
/// exception messages often contain file paths or document data. Stack
/// traces contain only code locations and are kept in debug builds.
class AppLogger {
  AppLogger({Logger? logger})
    : _logger =
          logger ??
          Logger(
            level: kReleaseMode ? Level.warning : Level.debug,
            printer: PrettyPrinter(methodCount: 0, errorMethodCount: 6),
          );

  final Logger _logger;

  void debug(String message) => _logger.d(message);

  void info(String message) => _logger.i(message);

  void warning(String message, {Object? error}) =>
      _logger.w(_withType(message, error));

  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      _logger.e(
        _withType(message, error),
        stackTrace: kReleaseMode ? null : stackTrace,
      );

  static String _withType(String message, Object? error) =>
      error == null ? message : '$message [${error.runtimeType}]';
}
