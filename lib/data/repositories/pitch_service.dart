import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/supabase_config.dart';
import 'payment_repository.dart';

final pitchServiceProvider = Provider<PitchService?>(
  (ref) => SupabaseConfig.isReady
      ? SupabasePitchService(SupabaseConfig.client)
      : null,
);

typedef Pitch = ({String id, String name});
typedef PitchSlot = ({
  String label,
  DateTime start,
  String state,
  int basePaisa,
});

String formatPkr(int paisa) =>
    'PKR ${(paisa / 100).toStringAsFixed(paisa % 100 == 0 ? 0 : 2)}';

class PitchHold {
  final String id;
  final int totalPaisa;
  final DateTime deadline;
  const PitchHold(this.id, this.totalPaisa, this.deadline);

  factory PitchHold.fromServer(Map<String, dynamic> row, DateTime sent) {
    final ttl = DateTime.parse(row['expires_at'] as String)
        .difference(DateTime.parse(row['server_now'] as String));
    // Translate the server interval once. Network latency cannot extend a hold.
    return PitchHold(
      row['id'] as String,
      (row['total_paisa'] as num).toInt(),
      sent.add(ttl),
    );
  }

  int secondsLeft(DateTime now) =>
      (deadline.difference(now).inMilliseconds / 1000).ceil().clamp(0, 420);
}

abstract interface class PitchService {
  Future<List<Pitch>?> pitches(String ground);
  Future<List<PitchSlot>> schedule(
    String ground,
    String pitch,
    String day,
    int minutes,
  );
  Stream<void> changes(String pitch);
  Future<PitchHold> hold(
    String ground,
    String pitch,
    DateTime start,
    int minutes,
    PaymentProviderOption method,
  );
  Future<void> chooseTeam(String id, String team);
  Future<void> release(String id);
}

class SupabasePitchService implements PitchService {
  final SupabaseClient client;
  SupabasePitchService(this.client);

  @override
  Future<List<Pitch>?> pitches(String ground) async {
    try {
      final rows = await client.rpc(
        'booking_pitches',
        params: {'p_ground': ground},
      ) as List;
      return [
        for (final row in rows)
          (id: row['id'] as String, name: row['name'] as String),
      ];
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202') return null;
      rethrow;
    }
  }

  @override
  Future<List<PitchSlot>> schedule(
    String ground,
    String pitch,
    String day,
    int minutes,
  ) async {
    final rows = await client.rpc(
      'pitch_schedule',
      params: {
        'p_ground': ground,
        'p_pitch': pitch,
        'p_day': day,
        'p_minutes': minutes,
      },
    ) as List;
    return [
      for (final r in rows)
        (
          label: r['slot_label'] as String,
          start: DateTime.parse(r['starts_at'] as String).toUtc(),
          state: r['state'] as String,
          basePaisa: (r['base_paisa'] as num).toInt(),
        ),
    ];
  }

  @override
  Stream<void> changes(String pitch) {
    final channel = client.channel('pitch-$pitch-${const Uuid().v4()}');
    late StreamController<void> events;
    void refresh() {
      if (events.hasListener) events.add(null);
    }

    events = StreamController<void>(
      onListen: () {
        channel
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'pitch_updates',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'pitch_id',
                value: pitch,
              ),
              callback: (_) => refresh(),
            )
            .subscribe((status, error) {
              if (status == RealtimeSubscribeStatus.subscribed) refresh();
            });
      },
      onCancel: () async {
        await client.removeChannel(channel);
      },
    );
    return events.stream;
  }

  @override
  Future<PitchHold> hold(
    String ground,
    String pitch,
    DateTime start,
    int minutes,
    PaymentProviderOption method,
  ) async {
    final sent = DateTime.now().toUtc();
    final result = await client.rpc(
      'hold_pitch',
      params: {
        'p_ground': ground,
        'p_pitch': pitch,
        'p_start': start.toUtc().toIso8601String(),
        'p_minutes': minutes,
        'p_method': method.apiValue,
      },
    );
    return PitchHold.fromServer(result as Map<String, dynamic>, sent);
  }

  @override
  Future<void> chooseTeam(String id, String team) async {
    await client.rpc(
      'choose_hold_team',
      params: {'p_booking': id, 'p_team': team},
    );
  }

  @override
  Future<void> release(String id) async {
    await client.rpc('release_pitch', params: {'p_booking': id});
  }
}
