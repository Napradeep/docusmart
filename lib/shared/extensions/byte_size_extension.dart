extension ByteSizeX on int {
  /// Human-readable size, for example `0 B`, `12.4 KB`, `3.1 MB`.
  String toReadableSize() {
    if (this < 1024) return '${this < 0 ? 0 : this} B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var value = this / 1024;
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final digits = value >= 100 ? 0 : 1;
    return '${value.toStringAsFixed(digits)} ${units[unit]}';
  }
}
