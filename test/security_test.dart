import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ground_zero/core/utils/error_handler.dart';
import 'package:ground_zero/core/utils/image_sanitizer.dart';
import 'package:ground_zero/core/utils/validators.dart';
import 'package:ground_zero/data/repositories/booking_repository.dart';
import 'package:ground_zero/data/repositories/checkin_repository.dart';
import 'package:ground_zero/features/booking/models/booking_model.dart';
import 'package:ground_zero/features/customer/models/ground_model.dart';

class _StubBookingRepo extends MockBookingRepository {
  final List<BookingModel> items;
  _StubBookingRepo(this.items);

  @override
  Future<List<BookingModel>> getAllBookings() async => items;

  @override
  Future<void> updateBookingStatus(String bookingId, BookingStatus newStatus) async {
    final idx = items.indexWhere((b) => b.id == bookingId);
    if (idx >= 0) {
      items[idx] = items[idx].copyWith(status: newStatus);
    }
  }
}

void main() {
  test('OTP errors offer a next step and hide backend details', () {
    expect(AppErrorHandler.friendlyMessage(const AuthException('invalid token')), contains('Incorrect code'));
    expect(AppErrorHandler.friendlyMessage(const AuthException('expired')), contains('expired'));
    expect(AppErrorHandler.friendlyMessage(const AuthException('throttled', statusCode: '429')), contains('Wait'));
    expect(AppErrorHandler.friendlyMessage(const AuthException('Database error finding user', statusCode: '500')), isNot(contains('Database')));
  });
  test('Email and server failures are distinct from connectivity failures', () {
    String message(String body, [String? status]) =>
        AppErrorHandler.friendlyMessage(
          AuthRetryableFetchException(message: body, statusCode: status),
        );

    expect(message('{"message":"Error sending confirmation email"}', '500'),
        contains('send the code'));
    expect(message('Error sending recovery email', '500'), contains('email'));
    expect(message('You can only send testing emails to your own email address', '500'),
        contains('test mode'));
    expect(message('Internal server error', '500'), contains('unavailable'));
    expect(message('Failed to fetch'), contains('connection'));
  });
  group('Validators', () {
    test('enforces strong password rules on signup', () {
      expect(Validators.validateStrongPassword('123456'), isNotNull);
      expect(Validators.validateStrongPassword('abcdefgh'), isNotNull);
      expect(Validators.validateStrongPassword('Abcdefgh'), isNotNull);
      for (final invalid in ['Abcd1!x', 'abcdef1!', 'ABCDEF1!', 'Abcdefg!', 'Abcdefg1', 'Abcdef1 ']) {
        expect(Validators.validateStrongPassword(invalid), isNotNull, reason: invalid);
      }
      expect(Validators.validateStrongPassword('Abcdef1!'), isNull);
    });

    test('validates email and phone formats', () {
      expect(Validators.validateEmail('bad-email'), isNotNull);
      expect(Validators.validateEmail('player@groundzero.sport'), isNull);
      expect(Validators.validatePhone('123'), isNotNull);
      expect(Validators.validatePhone('03001234567'), isNull);
    });
  });

  group('AppErrorHandler', () {
    test('hides raw Postgres double-booking errors behind friendly copy', () {
      final msg = AppErrorHandler.friendlyMessage(
        const PostgrestException(message: 'conflicting key value', code: '23P01'),
      );
      expect(msg, contains('already reserved'));
      expect(msg, isNot(contains('23P01')));
    });

    test('maps AuthException cleanly', () {
      final msg = AppErrorHandler.friendlyMessage(
        const AuthException('Invalid login credentials'),
      );
      expect(msg, contains('Invalid email or password'));
    });
  });

  group('ImageSanitizer', () {
    test('re-encodes and resizes oversized image to JPEG under 5 MB', () {
      final raw = img.Image(width: 2400, height: 1800);
      final rawBytes = Uint8List.fromList(img.encodePng(raw));
      final clean = ImageSanitizer.sanitizeToJpeg(rawBytes);
      expect(clean.length, lessThanOrEqualTo(ImageSanitizer.maxBytes));
      final decoded = img.decodeJpg(clean);
      expect(decoded, isNotNull);
      expect(decoded!.width, lessThanOrEqualTo(ImageSanitizer.maxDimension));
    });
  });

  group('MockCheckInRepository', () {
    test('verifies valid pass once and blocks reuse or wrong owner', () async {
      final booking = BookingModel(
        id: 'GZ-PASS1',
        groundId: 'g1',
        groundName: 'Rawal Arena',
        groundLocation: 'F-7',
        sportType: SportType.futsal,
        customerId: 'c1',
        customerName: 'Ali',
        customerPhone: '03001234567',
        ownerId: 'owner_1',
        date: '2026-12-12',
        timeSlot: '08:00 PM - 09:00 PM',
        totalPrice: 3500,
        status: BookingStatus.confirmed,
        paymentMethod: 'pay_at_venue',
        qrCodeData: 'GROUNDZERO:GZ-PASS1:mock_hmac_sig',
        createdAt: DateTime.now(),
      );

      final repo = MockCheckInRepository(_StubBookingRepo([booking]));
      final payload = await repo.getSignedQrPayload('GZ-PASS1');

      // Wrong owner rejected
      await expectLater(
        () => repo.verifyAndCheckIn(qrPayload: payload, ownerId: 'other_owner'),
        throwsException,
      );

      // Valid owner succeeds once
      final result = await repo.verifyAndCheckIn(qrPayload: payload, ownerId: 'owner_1');
      expect(result.bookingCode, equals('GZ-PASS1'));

      // Reuse blocked
      await expectLater(
        () => repo.verifyAndCheckIn(qrPayload: payload, ownerId: 'owner_1'),
        throwsException,
      );
    });
  });
}
