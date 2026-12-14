import 'package:ground_zero/data/demo/demo_data.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/data/repositories/booking_repository.dart';
import 'package:ground_zero/data/repositories/ground_repository.dart';
import 'package:ground_zero/data/repositories/repository_providers.dart';
import 'package:ground_zero/features/booking/models/booking_model.dart';
import 'package:ground_zero/features/booking/models/slot_availability.dart';
import 'package:ground_zero/features/booking/screens/slot_booking_screen.dart';
import 'package:ground_zero/features/customer/models/ground_model.dart';

const slot = '08:00 PM - 09:00 PM';

class _Grounds extends MockGroundRepository {
  @override
  Future<GroundModel?> getGroundById(String id) async => DemoData.grounds.first;
}

class _Bookings extends MockBookingRepository {
  final items = <BookingModel>[];
  @override
  Future<List<BookingModel>> getAllBookings() async => items;
}

class _Delayed extends MockBookingRepository {
  final first = Completer<SlotAvailability>();
  int calls = 0;
  @override
  Future<SlotAvailability> availability({
    required String groundId,
    required String date,
    required String courtName,
    required String? customerId,
  }) async {
    expect(date, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    if (courtName.startsWith('Pitch A')) return first.future;
    calls++;
    return calls == 1
        ? const SlotAvailability({slot}, {slot})
        : const SlotAvailability({}, {});
  }
}

void main() {
  test(
    'adjacent bookings remain open and overlapping intervals are blocked',
    () {
      const view = SlotAvailability({'20:00 - 21:30'}, {});
      expect(view.blocked(slot), isTrue);
      expect(view.blocked('09:00 PM - 11:00 PM'), isTrue);
      expect(view.blocked('21:30 - 22:30'), isFalse);
      expect(view.blocked('19:00 - 20:00'), isFalse);
      expect(
        view.alternatives(slot, [
          '23:00 - 00:00',
          '21:00 - 22:00',
          '19:00 - 20:00',
          '22:00 - 23:00',
        ]),
        ['19:00 - 20:00', '22:00 - 23:00'],
      );
    },
  );

  test('court persists across edits and availability is scoped to owner, pitch, ground and day', () async {
    final repo = _Bookings();
    final booking = BookingModel(
      id: 'b',
      groundId: 'g',
      courtName: 'B',
      groundName: 'Arena',
      groundLocation: 'F-7',
      sportType: SportType.futsal,
      customerId: 'player',
      customerName: 'Player',
      customerPhone: '',
      ownerId: 'o',
      date: '2026-12-20',
      timeSlot: slot,
      totalPrice: 3000,
      status: BookingStatus.pending,
      paymentMethod: 'Cash',
      qrCodeData: '',
      createdAt: DateTime.utc(2026),
    );
    repo.items.add(
      BookingModel.fromJson(booking.toJson())
          .copyWith(status: BookingStatus.confirmed),
    );
    Future<SlotAvailability> load({
      String court = 'B',
      String ground = 'g',
      String day = '2026-12-20',
      String player = 'player',
    }) => repo.availability(
      groundId: ground,
      date: day,
      courtName: court,
      customerId: player,
    );
    expect((await load()).yours(slot), true);
    expect((await load(player: 'other')).yours(slot), false);
    expect((await load(player: 'other')).blocked(slot), true);
    expect((await load(court: 'A')).blocked(slot), false);
    expect((await load(ground: 'other')).blocked(slot), false);
    expect((await load(day: '2026-12-21')).blocked(slot), false);
    repo.items[0] = booking.copyWith(status: BookingStatus.cancelled);
    expect((await load()).blocked(slot), false);
  });

  testWidgets(
    'late response from A cannot overwrite B, polling clears released slots',
    (tester) async {
      tester.view.physicalSize = const Size(430, 920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _Delayed();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            groundRepositoryProvider.overrideWithValue(_Grounds()),
            bookingRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: SlotBookingScreen(groundId: 'g')),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Pitch B (7v7)'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(repo.calls, 1);
      expect(
        find.textContaining('Yours'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join('|'),
      );
      repo.first.complete(const SlotAvailability({}, {}));
      await tester.pumpAndSettle();
      expect(repo.calls, 1);
      expect(
        find.textContaining('Yours'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join('|'),
      );
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(repo.calls, 2);
      expect(find.textContaining('Yours'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
