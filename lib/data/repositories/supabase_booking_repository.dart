import '../../features/booking/models/slot_availability.dart';
import '../../core/utils/error_handler.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';
import '../../features/booking/models/booking_model.dart';
import '../../features/customer/models/ground_model.dart';
import 'booking_repository.dart';

/// Supabase PostgreSQL + RPC implementation of BookingRepository.
class SupabaseBookingRepository implements BookingRepository {
  SupabaseClient get _client => SupabaseConfig.client;

  static const String _selectWithJoins =
      '*, grounds(name, location, sport_type), customer:profiles!bookings_customer_id_fkey(full_name, phone)';

  BookingModel _mapBookingRow(Map<String, dynamic> row) {
    final groundMap = row['grounds'] as Map<String, dynamic>?;
    final customerMap = row['customer'] as Map<String, dynamic>?;
    final sportStr = groundMap?['sport_type'] as String? ?? 'futsal';

    return BookingModel(
      id: row['id'] as String,
      groundId: row['ground_id'] as String,
      groundName: groundMap?['name'] as String? ?? 'Sports Ground',
      groundLocation: groundMap?['location'] as String? ?? '',
      sportType: SportType.values.firstWhere(
        (s) => s.name == sportStr,
        orElse: () => SportType.futsal,
      ),
      customerId: row['customer_id'] as String,
      customerName: customerMap?['full_name'] as String? ?? 'Player',
      customerPhone: customerMap?['phone'] as String? ?? '',
      ownerId: row['owner_id'] as String,
      date: row['booking_date'].toString().split('T').first,
      courtName: row['court_name'] as String? ?? 'Pitch A (5v5)',
      timeSlot: row['time_slot'] as String,
      totalPrice: (row['total_price'] as num).toDouble(),
      status: row['status'] == 'expired'
          ? BookingStatus.cancelled
          : BookingStatus.values.firstWhere(
              (s) => s.name == row['status'],
              orElse: () => BookingStatus.pending,
            ),
      paymentMethod: row['payment_method'] as String? ?? 'JazzCash / EasyPaisa',
      qrCodeData: row['qr_code_data'] as String? ?? '',
      createdAt:
          DateTime.tryParse(row['created_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  @override
  Future<List<BookingModel>> getAllBookings() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];

    try {
      final rows = await _client
          .from('bookings')
          .select(_selectWithJoins)
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(rows).map(_mapBookingRow).toList();
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to load bookings: ${e.message}');
    }
  }

  @override
  Future<List<BookingModel>> getBookingsForCustomer(String customerId) async {
    try {
      final rows = await _client
          .from('bookings')
          .select(_selectWithJoins)
          .eq('customer_id', customerId)
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(rows).map(_mapBookingRow).toList();
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to load your bookings: ${e.message}');
    }
  }

  @override
  Future<List<BookingModel>> getBookingsForOwner(String ownerId) async {
    try {
      final rows = await _client
          .from('bookings')
          .select(_selectWithJoins)
          .eq('owner_id', ownerId)
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(rows).map(_mapBookingRow).toList();
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to load booking requests: ${e.message}');
    }
  }

  @override
  Future<List<BookingModel>> getBookingsForGroundAndDate(
    String groundId,
    String date,
  ) async {
    try {
      final rows = await _client
          .from('bookings')
          .select(_selectWithJoins)
          .eq('ground_id', groundId)
          .eq('booking_date', date);

      return List<Map<String, dynamic>>.from(rows).map(_mapBookingRow).toList();
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to check ground schedule: ${e.message}');
    }
  }

  @override
  Future<Set<String>> getBookedSlotsForDate({
    required String groundId,
    required String date,
    String? courtName,
  }) async {
    try {
      final result = await _client.rpc(
        'get_booked_slots',
        params: {
          'p_ground_id': groundId,
          'p_booking_date': date,
          'p_court_name': courtName,
        },
      );

      final rows = List<Map<String, dynamic>>.from(result as List);
      return rows.map((r) => r['time_slot'] as String).toSet();
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to load slot availability: ${e.message}');
    }
  }

  @override
  Future<SlotAvailability> availability({
    required String groundId,
    required String date,
    required String courtName,
    required String? customerId,
  }) async {
    final booked = await getBookedSlotsForDate(
      groundId: groundId,
      date: date,
      courtName: courtName,
    );
    final user = _client.auth.currentUser;
    if (user == null || user.id != customerId || booked.isEmpty) {
      return SlotAvailability(booked, {});
    }
    final rows = await _client
        .from('bookings')
        .select('time_slot')
        .eq('ground_id', groundId)
        .eq('booking_date', date)
        .eq('court_name', courtName)
        .eq('customer_id', user.id)
        .inFilter('status', ['pending', 'confirmed']);
    return SlotAvailability(
      booked,
      rows.map((r) => r['time_slot'] as String).toSet(),
    );
  }

  @override
  Future<bool> isSlotAvailable({
    required String groundId,
    required String date,
    required String timeSlot,
    String? courtName,
  }) async {
    final booked = await getBookedSlotsForDate(
      groundId: groundId,
      date: date,
      courtName: courtName,
    );
    return !SlotAvailability(booked, {}).blocked(timeSlot);
  }

  @override
  Future<BookingModel> createBooking(
    BookingModel booking, {
    String courtName = 'Pitch A (5v5)',
  }) async {
    try {
      final rpcResult = await _client.rpc(
        'create_booking',
        params: {
          'p_ground_id': booking.groundId,
          'p_court_name': courtName,
          'p_booking_date': booking.date,
          'p_time_slot': booking.timeSlot,
          'p_payment_method': booking.paymentMethod,
          'p_status': booking.status.name,
        },
      );

      final createdId = (rpcResult as Map<String, dynamic>)['id'] as String;
      final row = await _client
          .from('bookings')
          .select(_selectWithJoins)
          .eq('id', createdId)
          .single();

      return _mapBookingRow(row);
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      rethrow;
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Unable to complete booking. Please try again.');
    }
  }

  @override
  Future<void> updateBookingStatus(
    String bookingId,
    BookingStatus newStatus,
  ) async {
    try {
      await _client.rpc(
        'update_booking_status',
        params: {'p_booking_id': bookingId, 'p_new_status': newStatus.name},
      );
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception(e.message);
    }
  }

  @override
  Future<void> cancelBooking(String bookingId) async {
    await updateBookingStatus(bookingId, BookingStatus.cancelled);
  }

  @override
  Future<double> getOwnerRevenue(String ownerId) async {
    try {
      final result = await _client.rpc(
        'get_owner_revenue',
        params: ownerId.isEmpty ? {} : {'p_owner_id': ownerId},
      );
      return (result as num?)?.toDouble() ?? 0.0;
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to fetch owner revenue: ${e.message}');
    }
  }
}
