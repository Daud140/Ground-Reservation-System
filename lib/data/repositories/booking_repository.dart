import '../../features/booking/models/slot_availability.dart';

import 'dart:convert';

import 'package:hive/hive.dart';

import '../../core/storage/hive_boxes.dart';
import '../../features/booking/models/booking_model.dart';

/// Abstract contract for Bookings and Reservations
abstract class BookingRepository {
  Future<SlotAvailability> availability({
    required String groundId,
    required String date,
    required String courtName,
    required String? customerId,
  });
  Future<List<BookingModel>> getAllBookings();
  Future<List<BookingModel>> getBookingsForCustomer(String customerId);
  Future<List<BookingModel>> getBookingsForOwner(String ownerId);
  Future<List<BookingModel>> getBookingsForGroundAndDate(
    String groundId,
    String date,
  );
  Future<Set<String>> getBookedSlotsForDate({
    required String groundId,
    required String date,
    String? courtName,
  });
  Future<bool> isSlotAvailable({
    required String groundId,
    required String date,
    required String timeSlot,
    String? courtName,
  });
  Future<BookingModel> createBooking(
    BookingModel booking, {
    String courtName = 'Pitch A (5v5)',
  });
  Future<void> updateBookingStatus(String bookingId, BookingStatus newStatus);
  Future<void> cancelBooking(String bookingId);
  Future<double> getOwnerRevenue(String ownerId);
}

/// Offline Hive-persisted Mock implementation for Mid-Term
class MockBookingRepository implements BookingRepository {
  @override
  Future<List<BookingModel>> getAllBookings() async {
    final bookingsBox = Hive.box(HiveBoxes.bookingsBox);
    final List<BookingModel> list = [];

    for (final key in bookingsBox.keys) {
      final raw = bookingsBox.get(key);
      if (raw != null) {
        list.add(
          BookingModel.fromJson(
            Map<String, dynamic>.from(jsonDecode(raw as String)),
          ),
        );
      }
    }

    // Sort by createdAt descending (most recent first)
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<List<BookingModel>> getBookingsForCustomer(String customerId) async {
    final all = await getAllBookings();
    return all.where((b) => b.customerId == customerId).toList();
  }

  @override
  Future<List<BookingModel>> getBookingsForOwner(String ownerId) async {
    final all = await getAllBookings();
    return all.where((b) => b.ownerId == ownerId).toList();
  }

  @override
  Future<List<BookingModel>> getBookingsForGroundAndDate(
    String groundId,
    String date,
  ) async {
    final all = await getAllBookings();
    return all.where((b) => b.groundId == groundId && b.date == date).toList();
  }

  @override
  Future<Set<String>> getBookedSlotsForDate({
    required String groundId,
    required String date,
    String? courtName,
  }) async {
    final bookings = await getBookingsForGroundAndDate(groundId, date);
    return bookings
        .where((b) => courtName == null || courtName == b.courtName)
        .where(
          (b) =>
              b.status == BookingStatus.pending ||
              b.status == BookingStatus.confirmed,
        )
        .map((b) => b.timeSlot)
        .toSet();
  }

  @override
  Future<SlotAvailability> availability({
    required String groundId,
    required String date,
    required String courtName,
    required String? customerId,
  }) async {
    final active = (await getBookingsForGroundAndDate(groundId, date)).where(
      (b) =>
          b.courtName == courtName &&
          (b.status == BookingStatus.confirmed ||
              b.status == BookingStatus.pending),
    );
    return SlotAvailability(
      active.map((b) => b.timeSlot).toSet(),
      active
          .where((b) => b.customerId == customerId)
          .map((b) => b.timeSlot)
          .toSet(),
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
    // 1. Strict Double Booking Validation Check
    final available = await isSlotAvailable(
      groundId: booking.groundId,
      date: booking.date,
      timeSlot: booking.timeSlot,
      courtName: courtName,
    );

    if (!available) {
      throw Exception(
        'Double-booking prevented: This slot (${booking.timeSlot}) is already reserved.',
      );
    }

    // 2. Persist to Hive
    final bookingsBox = Hive.box(HiveBoxes.bookingsBox);
    final saved = booking.copyWith(courtName: courtName);
    await bookingsBox.put(saved.id, jsonEncode(saved.toJson()));
    return saved;
  }

  @override
  Future<void> updateBookingStatus(
    String bookingId,
    BookingStatus newStatus,
  ) async {
    final bookingsBox = Hive.box(HiveBoxes.bookingsBox);
    final raw = bookingsBox.get(bookingId);
    if (raw == null) {
      throw Exception('Booking with ID $bookingId not found.');
    }

    final current = BookingModel.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw as String)),
    );
    final updated = current.copyWith(status: newStatus);
    await bookingsBox.put(bookingId, jsonEncode(updated.toJson()));
  }

  @override
  Future<void> cancelBooking(String bookingId) async {
    await updateBookingStatus(bookingId, BookingStatus.cancelled);
  }

  @override
  Future<double> getOwnerRevenue(String ownerId) async {
    final all = await getAllBookings();
    // Rule: When a booking is confirmed, increase owner's revenue by the booking amount.
    // Revenue must not increase for unconfirmed or cancelled bookings.
    // Cancelled bookings reduce it if they were already confirmed.
    return all
        .where(
          (b) =>
              (ownerId.isEmpty || b.ownerId == ownerId) &&
              (b.status == BookingStatus.confirmed ||
                  b.status == BookingStatus.completed),
        )
        .fold<double>(0.0, (sum, b) => sum + b.totalPrice);
  }
}
