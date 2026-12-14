import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive/hive.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/storage/hive_boxes.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../../data/repositories/supabase_ground_repository.dart';
import 'ground_model.dart';

final exploreGroundsProvider = FutureProvider.autoDispose<List<GroundModel>>((
  ref,
) {
  final repo = ref.watch(groundRepositoryProvider);
  return (repo is SupabaseGroundRepository
          ? repo.exploreGrounds()
          : repo.getAllGrounds())
      .timeout(const Duration(seconds: 15));
});

class LocationIssue implements Exception {
  const LocationIssue(this.reason, {this.settings = false});
  final String reason;
  final bool settings;
}

final locateProvider = Provider<Future<LatLng> Function()>(
  (_) => () async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationIssue(
        'Turn on location services to find nearby grounds.',
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationIssue(
        'Allow location access in your device settings.',
        settings: true,
      );
    }
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      throw const LocationIssue(
        'Location access declined. You can still search by sector.',
      );
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 12),
      ),
    );
    return LatLng(position.latitude, position.longitude);
  },
);

class ExplorePreference {
  static const key = 'explore.satellite';
  bool read() =>
      Hive.isBoxOpen(HiveBoxes.settingsBox) &&
      Hive.box(HiveBoxes.settingsBox).get(key) == true;
  Future<void> save(bool satellite) async {
    if (Hive.isBoxOpen(HiveBoxes.settingsBox)) {
      await Hive.box(HiveBoxes.settingsBox).put(key, satellite);
    }
  }
}

final explorePreferenceProvider = Provider((_) => ExplorePreference());
