import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/data/demo/demo_data.dart';
import 'package:ground_zero/data/repositories/booking_repository.dart';
import 'package:ground_zero/data/repositories/ground_repository.dart';
import 'package:ground_zero/data/repositories/payment_repository.dart';
import 'package:ground_zero/data/repositories/repository_providers.dart';
import 'package:ground_zero/features/booking/models/booking_model.dart';
import 'package:ground_zero/features/booking/screens/slot_booking_screen.dart';
import 'package:ground_zero/features/customer/models/ground_model.dart';

class _InMemoryBookingRepo extends MockBookingRepository {
  final List<BookingModel> items;
  _InMemoryBookingRepo(this.items);

  @override
  Future<List<BookingModel>> getAllBookings() async => items;

  @override
  Future<List<BookingModel>> getBookingsForGroundAndDate(
    String groundId,
    String date,
  ) async =>
      items.where((b) => b.groundId == groundId && b.date == date).toList();

  @override
  Future<void> updateBookingStatus(
    String bookingId,
    BookingStatus newStatus,
  ) async {
    final idx = items.indexWhere((b) => b.id == bookingId);
    if (idx >= 0) {
      items[idx] = items[idx].copyWith(status: newStatus);
    }
  }
}

class _InMemoryGroundRepo extends MockGroundRepository {
  @override
  Future<GroundModel?> getGroundById(String id) async => DemoData.grounds.first;
}

void main() {
  group('MockPaymentRepository', () {
    test('creates idempotent payment sessions and confirms booking on sandbox payment', () async {
      final booking = BookingModel(
        id: 'GZ-PAY1',
        groundId: 'ground_1',
        groundName: 'Rawal Sports Arena',
        groundLocation: 'F-7',
        sportType: SportType.futsal,
        customerId: 'c1',
        customerName: 'Ali',
        customerPhone: '03001234567',
        ownerId: 'owner_1',
        date: '2026-12-12',
        timeSlot: '08:00 PM - 09:00 PM',
        totalPrice: 3200,
        status: BookingStatus.pending,
        paymentMethod: 'JazzCash',
        qrCodeData: 'QR',
        createdAt: DateTime.now(),
      );

      final bookingRepo = _InMemoryBookingRepo([booking]);
      final paymentRepo = MockPaymentRepository(bookingRepo);

      final s1 = await paymentRepo.createPaymentSession(
        bookingId: 'GZ-PAY1',
        provider: PaymentProviderOption.jazzcash,
        idempotencyKey: 'idem-key-1',
      );
      final s2 = await paymentRepo.createPaymentSession(
        bookingId: 'GZ-PAY1',
        provider: PaymentProviderOption.jazzcash,
        idempotencyKey: 'idem-key-1',
      );

      expect(s1.paymentId, equals(s2.paymentId));
      expect(s1.status, equals('pending'));
      expect(s1.holdExpiresAt, isNotNull);

      final uiState = await paymentRepo.awaitServerConfirmation(
        bookingId: 'GZ-PAY1',
      );

      expect(uiState, equals(PaymentUiState.success));
      expect(
        await paymentRepo.getPaymentStatusForBooking('GZ-PAY1'),
        equals('succeeded'),
      );
      expect(bookingRepo.items.first.status, equals(BookingStatus.confirmed));
    });

    test('pay_at_venue initiates without hold expiration', () async {
      final booking = BookingModel(
        id: 'GZ-VENUE1',
        groundId: 'ground_1',
        groundName: 'Rawal Sports Arena',
        groundLocation: 'F-7',
        sportType: SportType.futsal,
        customerId: 'c1',
        customerName: 'Ali',
        customerPhone: '03001234567',
        ownerId: 'owner_1',
        date: '2026-12-12',
        timeSlot: '09:00 PM - 10:00 PM',
        totalPrice: 3200,
        status: BookingStatus.pending,
        paymentMethod: 'Pay at Venue',
        qrCodeData: 'QR',
        createdAt: DateTime.now(),
      );

      final paymentRepo = MockPaymentRepository(
        _InMemoryBookingRepo([booking]),
      );
      final session = await paymentRepo.createPaymentSession(
        bookingId: 'GZ-VENUE1',
        provider: PaymentProviderOption.payAtVenue,
        idempotencyKey: 'idem-venue-1',
      );

      expect(session.status, equals('initiated'));
      expect(session.holdExpiresAt, isNull);
    });
  });

  group('SlotBookingScreen Payment UI', () {
    testWidgets('displays JazzCash, EasyPaisa, and Pay at Venue options', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            groundRepositoryProvider.overrideWithValue(_InMemoryGroundRepo()),
            bookingRepositoryProvider.overrideWithValue(
              _InMemoryBookingRepo([]),
            ),
          ],
          child: const MaterialApp(
            home: SlotBookingScreen(groundId: 'ground_1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Payment Method'), findsOneWidget);
      expect(find.text('JazzCash'), findsOneWidget);
      expect(find.text('EasyPaisa'), findsOneWidget);
      expect(find.text('Pay at Venue'), findsOneWidget);
      for (final pair in const {
        'EasyPaisa': 'EasyPaisa Account',
        'Pay at Venue': 'Cash on Arrival',
        'JazzCash': 'JazzCash Wallet',
      }.entries) {
        final shortcut = find.text(pair.key);
        await tester.ensureVisible(shortcut);
        await tester.pumpAndSettle();
        await tester.tap(shortcut);
        await tester.pumpAndSettle();
        expect(find.text(pair.value), findsOneWidget);
      }
    });
  });
}
