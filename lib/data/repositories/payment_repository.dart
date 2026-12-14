import 'package:uuid/uuid.dart';

import '../../core/config/supabase_config.dart';
import '../../features/booking/models/booking_model.dart';
import 'booking_repository.dart';
import '../../features/auth/models/user_model.dart';

enum PaymentProviderOption {
  jazzcash,
  easypaisa,
  card,
  payAtVenue;

  bool get available => this != PaymentProviderOption.card;
  String get apiValue {
    switch (this) {
      case PaymentProviderOption.jazzcash:
        return 'jazzcash';
      case PaymentProviderOption.easypaisa:
        return 'easypaisa';
      case PaymentProviderOption.card:
        return 'card';
      case PaymentProviderOption.payAtVenue:
        return 'pay_at_venue';
    }
  }

  String get displayName {
    switch (this) {
      case PaymentProviderOption.jazzcash:
        return 'JazzCash';
      case PaymentProviderOption.easypaisa:
        return 'EasyPaisa';
      case PaymentProviderOption.card:
        return 'Card · unavailable';
      case PaymentProviderOption.payAtVenue:
        return 'Pay at Venue';
    }
  }
}

enum PaymentUiState {
  idle,
  processing,
  awaitingApproval,
  timedOut,
  success,
  failed,
  expiredHold,
}

class PaymentSessionResult {
  final String paymentId;
  final String bookingId;
  final PaymentProviderOption provider;
  final double amount;
  final String status;
  final String? checkoutUrl;
  final DateTime? holdExpiresAt;

  const PaymentSessionResult({
    required this.paymentId,
    required this.bookingId,
    required this.provider,
    required this.amount,
    required this.status,
    this.checkoutUrl,
    this.holdExpiresAt,
  });
}

/// Abstract contract for payment session creation and server-side status polling.
/// The client can NEVER set booking status to 'confirmed' directly.
abstract class PaymentRepository {
  Future<PaymentSessionResult> createPaymentSession({
    required String bookingId,
    required PaymentProviderOption provider,
    required String idempotencyKey,
    String returnUrl = 'groundzero://payment-return',
  });

  Future<String?> getPaymentStatusForBooking(String bookingId);

  /// Polls server-side payment & booking status every [interval] up to [timeout].
  Future<PaymentUiState> awaitServerConfirmation({
    required String bookingId,
    Duration timeout = const Duration(minutes: 2),
    Duration interval = const Duration(seconds: 3),
  });
}

class MockPaymentRepository implements PaymentRepository {
  MockPaymentRepository(this._bookingRepo);
  final BookingRepository _bookingRepo;
  static final Map<String, PaymentSessionResult> _sessionsByKey = {};
  static final Map<String, String> _statusByBooking = {};

  @override
  Future<PaymentSessionResult> createPaymentSession({
    required String bookingId,
    required PaymentProviderOption provider,
    required String idempotencyKey,
    String returnUrl = 'groundzero://payment-return',
  }) async {
    await Future.delayed(const Duration(milliseconds: 250));
    if (_sessionsByKey.containsKey(idempotencyKey)) {
      return _sessionsByKey[idempotencyKey]!;
    }

    final bookings = await _bookingRepo.getAllBookings();
    final match = bookings.where((b) => b.id == bookingId).toList();
    if (match.isEmpty) {
      throw Exception('Booking not found.');
    }
    final booking = match.first;

    final status = provider == PaymentProviderOption.payAtVenue
        ? 'initiated'
        : 'pending';
    final session = PaymentSessionResult(
      paymentId: 'pay_${const Uuid().v4().substring(0, 8)}',
      bookingId: bookingId,
      provider: provider,
      amount: booking.totalPrice,
      status: status,
      checkoutUrl: provider == PaymentProviderOption.payAtVenue
          ? null
          : 'https://sandbox.jazzcash.com.pk/CustomerPortal/transactionmanagement/merchantform/?return=$returnUrl',
      holdExpiresAt: provider == PaymentProviderOption.payAtVenue
          ? null
          : DateTime.now().add(const Duration(minutes: 7)),
    );

    _sessionsByKey[idempotencyKey] = session;
    _statusByBooking[bookingId] = status;
    return session;
  }

  @override
  Future<String?> getPaymentStatusForBooking(String bookingId) async {
    return _statusByBooking[bookingId];
  }

  @override
  Future<PaymentUiState> awaitServerConfirmation({
    required String bookingId,
    Duration timeout = const Duration(minutes: 2),
    Duration interval = const Duration(seconds: 3),
  }) async {
    // Offline/demo simulation of webhook confirmation
    await Future.delayed(const Duration(milliseconds: 300));
    _statusByBooking[bookingId] = 'succeeded';
    await _bookingRepo.updateBookingStatus(bookingId, BookingStatus.confirmed);
    return PaymentUiState.success;
  }
}

class SupabasePaymentRepository implements PaymentRepository {
  @override
  Future<PaymentSessionResult> createPaymentSession({
    required String bookingId,
    required PaymentProviderOption provider,
    required String idempotencyKey,
    String returnUrl = 'groundzero://payment-return',
  }) async {
    final id = SupabaseConfig.client.auth.currentUser?.id;
    if (id == UserModel.demoCustomerId || id == UserModel.demoOwnerId) {
      throw Exception('Payments are unavailable in the demo.');
    }
    final res = await SupabaseConfig.client.functions.invoke(
      'create-payment-session',
      body: {
        'booking_id': bookingId,
        'provider': provider.apiValue,
        'idempotency_key': idempotencyKey,
        'return_url': returnUrl,
      },
    );

    final data = res.data as Map<String, dynamic>?;
    if (res.status == 410) {
      throw Exception(
        'HOLD_EXPIRED: Reservation hold has expired. Please select a slot again.',
      );
    }
    if (res.status != 200 || data == null || data['payment'] == null) {
      throw Exception(
        data?['error'] ?? 'Could not initialize payment session.',
      );
    }

    final payment = data['payment'] as Map<String, dynamic>;
    if (payment['provider'] != provider.apiValue) {
      throw StateError('Unexpected payment method');
    }
    return PaymentSessionResult(
      paymentId: payment['id'] as String,
      bookingId: payment['booking_id'] as String,
      provider: provider,
      amount: (payment['amount'] as num).toDouble(),
      status: payment['status'] as String,
      checkoutUrl: data['checkout_url'] as String?,
      holdExpiresAt: DateTime.tryParse(
        data['hold_expires_at'] as String? ?? '',
      ),
    );
  }

  @override
  Future<String?> getPaymentStatusForBooking(String bookingId) async {
    final row = await SupabaseConfig.client
        .from('payments')
        .select('status')
        .eq('booking_id', bookingId)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return row?['status'] as String?;
  }

  @override
  Future<PaymentUiState> awaitServerConfirmation({
    required String bookingId,
    Duration timeout = const Duration(minutes: 2),
    Duration interval = const Duration(seconds: 3),
  }) async {
    final deadline = DateTime.now().add(timeout);

    while (DateTime.now().isBefore(deadline)) {
      final paymentRow = await SupabaseConfig.client
          .from('payments')
          .select('status')
          .eq('booking_id', bookingId)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();

      final bookingRow = await SupabaseConfig.client
          .from('bookings')
          .select('status, hold_expires_at')
          .eq('id', bookingId)
          .maybeSingle();

      final payStatus = paymentRow?['status'] as String?;
      final bookStatus = bookingRow?['status'] as String?;

      if (payStatus == 'succeeded' && bookStatus == 'confirmed') {
        return PaymentUiState.success;
      }
      if (payStatus == 'failed') {
        return PaymentUiState.failed;
      }
      if (payStatus == 'refund_required' || bookStatus == 'expired') {
        return PaymentUiState.expiredHold;
      }

      await Future.delayed(interval);
    }

    return PaymentUiState.timedOut;
  }
}
