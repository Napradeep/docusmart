import 'package:docusmart/shared/widgets/app_splash_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'splash supports large text and reduced motion in $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(320, 480);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(320, 480),
                textScaler: TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: Scaffold(body: AppSplashView()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('DocuSmart'), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );
  }
}
