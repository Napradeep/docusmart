import 'dart:io';
import 'dart:ui';

import 'package:open_filex/open_filex.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

/// Shares files through the system share sheet.
abstract interface class ShareService {
  /// [origin] anchors the share popover on iPad.
  Future<void> shareFiles(
    List<File> files, {
    required List<String> mimeTypes,
    Rect? origin,
  });
}

class PlatformShareService implements ShareService {
  const PlatformShareService();

  @override
  Future<void> shareFiles(
    List<File> files, {
    required List<String> mimeTypes,
    Rect? origin,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          for (var i = 0; i < files.length; i++)
            XFile(files[i].path, mimeType: mimeTypes[i]),
        ],
        sharePositionOrigin: origin,
      ),
    );
  }
}

enum ExternalOpenResult { opened, noApp, failed }

/// Opens a file in another installed app.
abstract interface class ExternalAppLauncher {
  Future<ExternalOpenResult> open(File file, {required String mimeType});
}

class PlatformExternalAppLauncher implements ExternalAppLauncher {
  const PlatformExternalAppLauncher();

  @override
  Future<ExternalOpenResult> open(File file, {required String mimeType}) async {
    final result = await OpenFilex.open(file.path, type: mimeType);
    return switch (result.type) {
      ResultType.done => ExternalOpenResult.opened,
      ResultType.noAppToOpen => ExternalOpenResult.noApp,
      _ => ExternalOpenResult.failed,
    };
  }
}

/// Sends a PDF to the system print dialog.
abstract interface class PrintService {
  /// Returns false when the user cancelled the print dialog.
  Future<bool> printPdf(File file, {required String jobName});
}

class PlatformPrintService implements PrintService {
  const PlatformPrintService();

  @override
  Future<bool> printPdf(File file, {required String jobName}) =>
      Printing.layoutPdf(
        name: jobName,
        // The file is printed as it is; the page format is ignored.
        onLayout: (_) => file.readAsBytes(),
      );
}
