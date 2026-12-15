import 'app_failure.dart';

/// The outcome of a repository call: either [Ok] with a value or [Err] with
/// an [AppFailure]. Repositories return this instead of throwing.
sealed class Result<T> {
  const Result();

  R fold<R>(R Function(T value) onOk, R Function(AppFailure failure) onErr) {
    return switch (this) {
      Ok<T>(:final value) => onOk(value),
      Err<T>(:final failure) => onErr(failure),
    };
  }
}

final class Ok<T> extends Result<T> {
  const Ok(this.value);

  final T value;
}

final class Err<T> extends Result<T> {
  const Err(this.failure);

  final AppFailure failure;
}
