import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/core/utils/validators.dart';
import 'package:ground_zero/features/auth/screens/login_screen.dart';

void main() {
  test(
    'Pakistan mobile formats normalise without accepting foreign numbers',
    () {
      for (final phone in [
        '03001234567',
        '+92 300 1234567',
        '300-1234567',
        '00923001234567',
      ]) {
        expect(Validators.pakistanMobile(phone), '+923001234567');
      }
      for (final phone in [
        '+1 310 444 1212',
        '02112345678',
        '0300123',
        '+92+3001234567',
      ]) {
        expect(Validators.pakistanMobile(phone), isNull);
      }
    },
  );

  testWidgets('390x844 keyboard, validation, back and draft retention', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(top: 44);
    tester.view.viewInsets = const FakeViewPadding(bottom: 350);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: LoginScreen(initialIsLogin: false)),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    void fits() {
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scroll.position.maxScrollExtent, 0);
      expect(find.text('Try the demo').hitTestable(), findsOneWidget);
      expect(find.text('Continue with Google').hitTestable(), findsOneWidget);
    }

    fits();
    await tester.tap(find.text('Arena Owner'));
    await tester.enterText(fields.at(0), 'Ali Raza');
    await tester.enterText(fields.at(1), 'ali@example.org');
    await tester.enterText(fields.at(2), '1234');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Use a mobile'), findsOneWidget);
    await tester.enterText(fields.at(2), '03001234567');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    await tester.enterText(fields.first, 'Example!123');
    await tester.enterText(fields.last, 'Example!123');
    await tester.pumpAndSettle();
    fits();
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    expect(tester.widget<TextField>(fields.first).controller!.text, 'Ali Raza');
    expect(find.text('+923001234567'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(fields.first).controller!.text,
      'Example!123',
    );
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    expect(tester.takeException(), isNull);
  });
}
