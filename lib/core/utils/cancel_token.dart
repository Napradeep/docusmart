import '../errors/app_exception.dart';

/// Lets the UI cancel a long-running job. The job checks [throwIfCancelled]
/// between steps.
class CancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  void throwIfCancelled() {
    if (_cancelled) throw const OperationCancelledException();
  }
}
