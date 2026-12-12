import '../../core/config/supabase_config.dart';
import '../../features/booking/models/booking_model.dart';
import 'booking_repository.dart';

class CheckInResult {
  final String bookingCode;
  final String courtName;
  final String timeSlot;
  final DateTime checkedInAt;

  const CheckInResult({
    required this.bookingCode,
    required this.courtName,
    required this.timeSlot,
    required this.checkedInAt,
  });
}

/// Abstract contract for QR match-pass signing and owner check-in verification.
abstract class CheckInRepository {
  Future<String> getSignedQrPayload(String bookingId);
  Future<CheckInResult> verifyAndCheckIn({
    required String qrPayload,
    required String ownerId,
  });
}

/// Offline / test implementation using BookingRepository.
class MockCheckInRepository implements CheckInRepository {
  MockCheckInRepository(this._bookingRepo);
  final BookingRepository _bookingRepo;
  static final Set<String> _checkedInIds = {};

  @override
  Future<String> getSignedQrPayload(String bookingId) async {
    return 'GROUNDZERO:$bookingId:mock_hmac_sig';
  }

  @override
  Future<CheckInResult> verifyAndCheckIn({
    required String qrPayload,
    required String ownerId,
  }) async {
    final parts = qrPayload.trim().split(':');
    if (parts.length != 3 || parts[0] != 'GROUNDZERO') {
      throw Exception('Invalid QR pass format.');
    }

    final bookingId = parts[1];
    final all = await _bookingRepo.getAllBookings();
    final match = all.where((b) => b.id == bookingId).toList();
    if (match.isEmpty) {
      throw Exception('Booking not found.');
    }

    final booking = match.first;
    if (booking.ownerId != ownerId) {
      throw Exception('You are not authorized to check in this ground.');
    }
    if (_checkedInIds.contains(booking.id)) {
      throw Exception('This match pass has already been checked in.');
    }
    if (booking.status != BookingStatus.confirmed) {
      throw Exception('Only confirmed bookings can be checked in.');
    }

    _checkedInIds.add(booking.id);
    await _bookingRepo.updateBookingStatus(booking.id, BookingStatus.completed);

    return CheckInResult(
      bookingCode: booking.id,
      courtName: 'Pitch A (5v5)',
      timeSlot: booking.timeSlot,
      checkedInAt: DateTime.now(),
    );
  }
}

/// Live Supabase Edge Function implementation.
class SupabaseCheckInRepository implements CheckInRepository {
  @override
  Future<String> getSignedQrPayload(String bookingId) async {
    final res = await SupabaseConfig.client.functions.invoke(
      'sign-qr-pass',
      body: {'booking_id': bookingId},
    );
    final data = res.data as Map<String, dynamic>?;
    if (data == null || data['payload'] == null) {
      throw Exception(data?['error'] ?? 'Unable to generate signed QR pass.');
    }
    return data['payload'] as String;
  }

  @override
  Future<CheckInResult> verifyAndCheckIn({
    required String qrPayload,
    required String ownerId,
  }) async {
    final res = await SupabaseConfig.client.functions.invoke(
      'verify-checkin',
      body: {'qr_payload': qrPayload},
    );
    final data = res.data as Map<String, dynamic>?;
    if (res.status != 200 || data?['success'] != true) {
      throw Exception(data?['error'] ?? 'Check-in verification failed.');
    }
    final booking = data!['booking'] as Map<String, dynamic>;
    return CheckInResult(
      bookingCode: booking['booking_code'] as String,
      courtName: booking['court_name'] as String? ?? 'Pitch',
      timeSlot: booking['time_slot'] as String? ?? '',
      checkedInAt: DateTime.tryParse(booking['checked_in_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
