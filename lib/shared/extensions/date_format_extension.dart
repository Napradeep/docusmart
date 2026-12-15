import 'package:flutter/material.dart';

extension DateFormatX on DateTime {
  /// Locale-aware date, for example "13 Dec 2026".
  String formatDate(BuildContext context) =>
      MaterialLocalizations.of(context).formatMediumDate(toLocal());

  /// Locale-aware date and time, for example "13 Dec 2026, 9:41 AM".
  String formatDateTime(BuildContext context) {
    final l = MaterialLocalizations.of(context);
    final local = toLocal();
    return '${l.formatMediumDate(local)}, '
        '${l.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }
}
