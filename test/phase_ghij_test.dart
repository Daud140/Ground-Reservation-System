import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/features/customer/screens/player_tour.dart';
import 'package:ground_zero/features/booking/screens/held_checkout.dart';
import 'package:ground_zero/core/constants/app_colors.dart';
import 'package:ground_zero/core/theme/app_theme.dart';
import 'package:ground_zero/data/repositories/payment_repository.dart';
import 'package:ground_zero/data/repositories/pitch_service.dart';

class _Hold extends Fake implements PitchService {
  int attempts = 0;
  @override
  Future<void> chooseTeam(String id, String team) async {
    if (++attempts == 1) throw StateError('offline');
  }
}

class _Pay extends Fake implements PaymentRepository {
  int calls = 0;
  @override
  Future<PaymentSessionResult> createPaymentSession({
    required String bookingId,
    required PaymentProviderOption provider,
    required String idempotencyKey,
    String returnUrl = 'groundzero://payment-return',
  }) async {
    calls++;
    return PaymentSessionResult(
      paymentId: 'p',
      bookingId: bookingId,
      provider: provider,
      amount: 3700,
      status: 'initiated',
    );
  }
}

void main() {
  testWidgets(
    'tour advances through all six steps, replays and skips on narrow screens',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final keys = List.generate(6, (_) => GlobalKey());
      var active = true;
      await t.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (_, update) => Stack(
              children: [
                Column(
                  children: [
                    for (final k in keys)
                      SizedBox(key: k, width: 80, height: 60),
                    TextButton(
                      onPressed: () => update(() => active = true),
                      child: const Text('Replay tour'),
                    ),
                  ],
                ),
                if (active)
                  PlayerTour(
                    targets: keys,
                    onClose: () => update(() => active = false),
                  ),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      for (var i = 1; i <= 6; i++) {
        expect(find.textContaining('$i / 6'), findsOneWidget);
        await t.tap(find.text(i == 6 ? 'Done' : 'Next'));
        await t.pumpAndSettle();
      }
      expect(find.byType(PlayerTour), findsNothing);
      await t.tap(find.text('Replay tour'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      expect(find.byType(PlayerTour), findsNothing);
    },
  );
  test('split is formatted using integer paisa and actual paid count', () {
    expect(
      splitLabel({'share': 37000, 'paid': 6, 'count': 10}, 370000),
      contains('Your share Rs 370 of Rs 3,700 · 6 of 10 paid'),
    );
  });
  test('body, muted text and lime button contrast', () {
    for (final pair in [
      (AppColors.textSecondaryLight, AppColors.backgroundLight),
      (AppColors.textPrimaryLight, AppColors.surfaceLight),
      (AppColors.textPrimaryDark, AppColors.backgroundDark),
      (AppColors.textSecondaryDark, AppColors.surfaceDark),
      (AppTheme.ink, AppTheme.limeFill),
    ]) {
      final ratio =
          (pair.$1.computeLuminance() + .05) /
          (pair.$2.computeLuminance() + .05);
      expect(ratio > 1 ? ratio : 1 / ratio, greaterThanOrEqualTo(4.5));
    }
  });
  testWidgets(
    'pre-session error keeps hold and double tap starts one payment',
    (t) async {
      final service = _Hold();
      final pay = _Pay();
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => TextButton(
              onPressed: () => showDialog<void>(
                context: c,
                builder: (_) => HeldCheckout(
                  hold: PitchHold(
                    'hold',
                    370000,
                    DateTime.now().add(const Duration(minutes: 7)),
                  ),
                  service: service,
                  payments: pay,
                  method: PaymentProviderOption.payAtVenue,
                  summary: 'Court A',
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
      expect(pay.calls, 0);
      await t.tap(find.text('Retry'));
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(pay.calls, 1);
      expect(find.byType(HeldCheckout), findsNothing);
    },
  );
}
