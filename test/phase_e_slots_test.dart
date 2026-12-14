import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/data/demo/demo_data.dart';
import 'package:ground_zero/data/repositories/ground_repository.dart';
import 'package:ground_zero/data/repositories/payment_repository.dart';
import 'package:ground_zero/data/repositories/pitch_service.dart';
import 'package:ground_zero/data/repositories/repository_providers.dart';
import 'package:ground_zero/features/booking/models/slot_availability.dart';
import 'package:ground_zero/features/booking/screens/held_checkout.dart';
import 'package:ground_zero/features/booking/screens/slot_booking_screen.dart';
import 'package:ground_zero/features/customer/models/ground_model.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _Ground extends MockGroundRepository {
  @override
  Future<GroundModel?> getGroundById(String id) async => DemoData.grounds.first;
}

class _Service implements PitchService {
  final notifications = StreamController<void>.broadcast();
  String state = 'open';
  String? team;
  int releases = 0, holds = 0;
  bool conflict = false;
  int duration = 0;
  String? watched;
  @override
  Future<List<Pitch>> pitches(String ground) async => [
    (id: 'p1', name: 'North'),
    (id: 'p2', name: 'South'),
  ];
  @override
  Stream<void> changes(String pitch) {
    watched = pitch;
    return notifications.stream;
  }

  @override
  Future<List<PitchSlot>> schedule(
    String ground,
    String pitch,
    String day,
    int minutes,
  ) async {
    duration = minutes;
    return [
      for (final hour in [18, 19, 20])
        (
          label:
              '$hour:00 - ${hour + minutes ~/ 60}:${minutes == 90 ? '30' : '00'}',
          start: DateTime.utc(2030, 1, 1, hour - 5),
          state: hour == 18 ? state : 'open',
          basePaisa: minutes * 5000,
        ),
    ];
  }

  @override
  Future<PitchHold> hold(
    String ground,
    String pitch,
    DateTime start,
    int minutes,
    PaymentProviderOption method,
  ) async {
    holds++;
    if (conflict) {
      state = 'booked';
      throw const PostgrestException(message: 'overlap', code: '23P01');
    }
    return PitchHold(
      'hold',
      420000,
      DateTime.now().add(const Duration(minutes: 7)),
    );
  }

  @override
  Future<void> chooseTeam(String id, String name) async {
    team = name;
  }

  @override
  Future<void> release(String id) async {
    releases++;
  }
}

class _Payment extends Fake implements PaymentRepository {
  int calls = 0;
  bool fail = false;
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
      amount: 4200,
      status: fail ? 'failed' : 'initiated',
    );
  }
}

void main() {
  test(
    'server-relative deadline survives clock offset and never becomes negative',
    () {
      final start = DateTime.utc(2031);
      final h = PitchHold.fromServer({
        'server_now': '2026-01-01T00:00:00Z',
        'expires_at': '2026-01-01T00:07:00Z',
        'id': 'h',
        'total_paisa': 300000,
      }, start);
      expect(h.secondsLeft(start), 420);
      expect(h.secondsLeft(start.add(const Duration(seconds: 419))), 1);
      expect(h.secondsLeft(start.add(const Duration(minutes: 10))), 0);
      expect(formatPkr(150025), 'PKR 1500.25');
    },
  );
  test(
    'server availability never double counts partially overlapping options',
    () {
      const slots = SlotAvailability.exact({'18:00 - 19:30'}, {});
      expect(slots.blocked('19:00 - 20:30'), false);
      expect(
        slots.alternatives('18:00 - 19:30', [
          '19:00 - 20:30',
          '20:00 - 21:30',
        ]).first,
        '19:00 - 20:30',
      );
    },
  );

  Future<void> render(WidgetTester t, _Service service, _Payment pay) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    addTearDown(service.notifications.close);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          groundRepositoryProvider.overrideWithValue(_Ground()),
          pitchServiceProvider.overrideWithValue(service),
          paymentRepositoryProvider.overrideWithValue(pay),
        ],
        child: const MaterialApp(home: SlotBookingScreen(groundId: 'g')),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String text) async {
    final f = find.text(text);
    if (f.hitTestable().evaluate().isEmpty) {
      await Scrollable.ensureVisible(t.element(f), alignment: .4);
      await t.pumpAndSettle();
    }
    await t.tap(f);
    // The hold keeps an animated busy indicator behind the modal.
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets(
    'scope changes, realtime, hold cancellation and collision recovery',
    (t) async {
      final service = _Service();
      await render(t, service, _Payment());
      expect(service.watched, 'p1');
      await tap(t, 'South');
      expect(service.watched, 'p2');
      for (final mins in [120, 60, 90]) {
        await tap(t, '$mins min');
        expect(service.duration, mins);
      }
      for (final state in ['booked', 'yours', 'open']) {
        service.state = state;
        service.notifications.add(null);
        await t.pump();
        await t.pumpAndSettle();
        final suffix = state == 'open'
            ? ''
            : state == 'booked'
            ? ' · Booked'
            : ' · Yours';
        expect(find.text('18:00 - 19:30$suffix'), findsOneWidget);
      }
      await tap(t, '18:00 - 19:30');
      await tap(t, 'Hold slot');
      expect(find.text('Your squad'), findsOneWidget);
      await tap(t, 'Cancel hold');
      expect(service.releases, 1);
      service.conflict = true;
      await tap(t, '18:00 - 19:30');
      await tap(t, 'Hold slot');
      expect(find.textContaining('Nearest available times'), findsOneWidget);
      expect(find.text('18:00 - 19:30 · Booked'), findsOneWidget);
      expect(service.releases, 1);
      await t.pumpWidget(const SizedBox());
      expect(service.notifications.hasListener, isFalse);
    },
  );

  testWidgets(
    'a failed session releases once and preserves the squad choice until payment',
    (t) async {
      final service = _Service();
      final payment = _Payment()..fail = true;
      await render(t, service, payment);
      await tap(t, '90 min');
      await tap(t, '18:00 - 19:30');
      await tap(t, 'Hold slot');
      await tap(t, 'Lime');
      await tap(t, 'Proceed to pay');
      expect(service.team, 'lime');
      expect(service.releases, 1);
      expect(payment.calls, 1);
      expect(find.textContaining('Payment failed'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final expire in [true, false]) {
    testWidgets('server countdown and venue payment expire=$expire', (t) async {
      var now = DateTime.utc(2026);
      final payment = _Payment();
      CheckoutResult? outcome;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                outcome = await showDialog<CheckoutResult>(
                  context: ctx,
                  builder: (_) => HeldCheckout(
                    hold: PitchHold(
                      'hold',
                      420000,
                      now.add(const Duration(minutes: 7)),
                    ),
                    service: _Service(),
                    payments: payment,
                    method: PaymentProviderOption.payAtVenue,
                    summary: 'South',
                    now: () => now,
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tap(t, 'Open');
      expect(find.text('Held for 7:00'), findsOneWidget);
      now = now.add(const Duration(minutes: 6, seconds: 59));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Held for 0:01'), findsOneWidget);
      if (expire) {
        now = now.add(const Duration(seconds: 3));
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
      } else {
        await tap(t, 'Send request');
      }
      expect(outcome, expire ? CheckoutResult.expired : CheckoutResult.booked);
      expect(payment.calls, expire ? 0 : 1);
    });
  }
}
