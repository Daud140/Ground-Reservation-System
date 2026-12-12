import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ground_zero/core/storage/hive_boxes.dart';
import 'package:ground_zero/core/theme/theme_provider.dart';
import 'package:ground_zero/data/demo/fake_database.dart';
import 'package:ground_zero/data/repositories/repository_providers.dart';
import 'package:ground_zero/data/repositories/gemini_ai_repository.dart';
import 'package:ground_zero/features/notifications/providers/notification_provider.dart';
import 'package:ground_zero/features/payment/providers/payment_provider.dart';
import 'package:ground_zero/features/booking/models/booking_model.dart';

void main() {
  setUp(() async {
    FakeDatabase.instance.init();
    await Hive.openBox(HiveBoxes.settingsBox, bytes: Uint8List(0));
    await Hive.openBox(HiveBoxes.favoritesBox, bytes: Uint8List(0));
  });
  tearDown(Hive.close);
  test('Theme, notifications, selected wallet and favorites survive provider recreation', () async {
    final first = ProviderContainer();
    first.read(themeProvider.notifier).setTheme(ThemeMode.dark);
    first.read(notificationsProvider.notifier).markAllAsRead();
    final wallet = first.read(paymentMethodsProvider)[1];
    first.read(selectedPaymentMethodProvider.notifier).selectMethod(wallet);
    final repo = first.read(groundRepositoryProvider);
    final id = (await repo.getAllGrounds()).first.id;
    expect(await repo.toggleFavorite(id), isTrue);
    first.dispose();
    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    expect(restored.read(themeProvider), ThemeMode.dark);
    expect(restored.read(notificationsProvider), isNotEmpty);
    expect(restored.read(unreadNotificationsCountProvider), 0);
    expect(restored.read(selectedPaymentMethodProvider).id, wallet.id);
    expect(
      await restored.read(groundRepositoryProvider).getFavoriteGroundIds(),
      contains(id),
    );
    expect(restored.read(aiRepositoryProvider), isA<GeminiAiRepository>());
  });
  test(
    'A booked slot is blocked and the owner only sees their own reservations',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final repo = container.read(bookingRepositoryProvider);
      final booked = (await repo.getAllBookings()).firstWhere(
        (b) => b.status == BookingStatus.confirmed,
      );
      final available = await repo.getBookedSlotsForDate(
        groundId: booked.groundId,
        date: booked.date,
      );
      expect(available, contains(booked.timeSlot));
      await expectLater(
        repo.createBooking(booked.copyWith(id: 'duplicate')),
        throwsException,
      );
      final own = await repo.getBookingsForOwner(booked.ownerId);
      expect(own, isNotEmpty);
      expect(own.every((b) => b.ownerId == booked.ownerId), isTrue);
      expect(await repo.getBookingsForOwner('unrelated-owner'), isEmpty);
    },
  );
}
