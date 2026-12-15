import 'package:flutter/material.dart';

/// The DocuSmart logo: a document with a magnifying glass on a blue tile.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 32});

  static const String asset = 'assets/images/app_logo.png';

  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      // A missing asset should never break a screen.
      errorBuilder: (context, error, stackTrace) =>
          SizedBox.square(dimension: size),
    );
  }
}
