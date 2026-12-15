import 'dart:io';

import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

void main() {
  final mapper = ErrorMapper(silentLogger());

  test('maps file system errors by errno', () {
    expect(
      mapper.map(const PathNotFoundException('x', OSError('', 2))),
      isA<MissingFileFailure>(),
    );
    expect(
      mapper.map(const FileSystemException('x', 'p', OSError('', 13))),
      isA<PermissionFailure>(),
    );
    expect(
      mapper.map(const FileSystemException('x', 'p', OSError('', 28))),
      isA<LowStorageFailure>(),
    );
    expect(mapper.map(const FileSystemException('x')), isA<UnknownFailure>());
  });

  test('maps app exceptions', () {
    expect(
      mapper.map(const PathTraversalException()),
      isA<UnsupportedFileFailure>(),
    );
    expect(
      mapper.map(const InvalidInputException('Bad name')),
      const InvalidInputFailure('Bad name'),
    );
    expect(mapper.map(const FormatException()), isA<CorruptedFileFailure>());
    expect(mapper.map(StateError('x')), isA<UnknownFailure>());
  });

  test('user messages never contain the file path', () {
    const secret = '/private/var/mobile/secret-contract.pdf';
    final failure = mapper.map(
      const FileSystemException('open failed', secret, OSError('', 13)),
    );
    expect(failure.message.contains(secret), isFalse);
  });

  test('guard returns Ok or Err', () async {
    final ok = await mapper.guard('test', () async => 42);
    expect(ok, isA<Ok<int>>().having((r) => r.value, 'value', 42));

    final err = await mapper.guard<int>(
      'test',
      () async => throw const FileSystemException('x', 'p', OSError('', 28)),
    );
    expect(
      err,
      isA<Err<int>>().having(
        (r) => r.failure,
        'failure',
        isA<LowStorageFailure>(),
      ),
    );
  });
}
