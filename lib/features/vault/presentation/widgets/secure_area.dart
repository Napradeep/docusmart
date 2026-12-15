import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../../core/security/secure_window.dart';

/// Blocks screenshots (Android) and hides the app-switcher preview (iOS)
/// while shown, and reports touches so the vault does not lock in use.
class SecureArea extends StatefulWidget {
  const SecureArea({
    super.key,
    required this.secureWindow,
    required this.onActivity,
    required this.child,
  });

  final SecureWindow secureWindow;
  final VoidCallback onActivity;
  final Widget child;

  @override
  State<SecureArea> createState() => _SecureAreaState();
}

class _SecureAreaState extends State<SecureArea> {
  late final SecureWindow _window;

  @override
  void initState() {
    super.initState();
    _window = widget.secureWindow;
    unawaited(_window.protect());
  }

  @override
  void dispose() {
    unawaited(_window.release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => widget.onActivity(),
      child: widget.child,
    );
  }
}
