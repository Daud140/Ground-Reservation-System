import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'ground_model.dart';

const twinCities = LatLng(33.642, 73.055);

// Approximate neighbourhood centres for older Twin Cities listings only.
// Never write them back as ground coordinates or use them for precise distances.
const _areas = {
  'f-7': LatLng(33.721, 73.056),
  'e-11': LatLng(33.699, 72.978),
  'f-10': LatLng(33.695, 73.012),
  'ayub': LatLng(33.566, 73.084),
  'blue area': LatLng(33.710, 73.063),
  'g-6': LatLng(33.714, 73.087),
  'chaklala': LatLng(33.591, 73.092),
  'bahria town phase 4': LatLng(33.549, 73.124),
};

extension ExploreGround on GroundModel {
  LatLng? get mapPoint {
    if (point != null) return point;
    final text = '$location $address $name'.toLowerCase();
    for (final entry in _areas.entries) {
      if (RegExp(r'\b' + RegExp.escape(entry.key) + r'\b').hasMatch(text)) {
        return entry.value;
      }
    }
    return null;
  }

  bool get floodlit => facilities.any(
    (s) =>
        RegExp(
          r'\bflood[ -]?(?:lights?|lighting|lit)\b',
          caseSensitive: false,
        ).hasMatch(s) &&
        !RegExp(r'\b(no|without)\b', caseSensitive: false).hasMatch(s),
  );

  bool openAt(DateTime instant) {
    if (!isActive) return false;
    final now = instant.toUtc().add(const Duration(hours: 5));
    int? minutes(String text) {
      final match = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)(?::\d\d(?:\.\d+)?)?$')
          .firstMatch(text.trim());
      return match == null
          ? null
          : int.parse(match[1]!) * 60 + int.parse(match[2]!);
    }

    for (final back in [0, 1]) {
      final weekday = now.subtract(Duration(days: back)).weekday;
      final rule = hours[weekday % 7];
      if (rule?.closed ?? !(weekday >= 6 ? weekendOpen : weekdayOpen)) continue;
      final start = minutes(rule?.open ?? openTime),
          end = minutes(rule?.close ?? closeTime);
      if (start == null || end == null) continue;
      final time = back * 1440 + now.hour * 60 + now.minute;
      if (time >= start && time < (end <= start ? end + 1440 : end)) {
        return true;
      }
    }
    return false;
  }

  String get pinPrice {
    final amount = pricePerHour;
    if (amount >= 1000 && amount % 100 == 0) {
      return 'Rs ${(amount / 1000).toStringAsFixed(amount % 1000 == 0 ? 0 : 1)}k';
    }
    return 'Rs ${amount.toStringAsFixed(amount % 1 == 0 ? 0 : 2)}';
  }
}

class ExploreFilter {
  String query = '';
  SportType? sport;
  bool open = false, cheap = false, lights = false, nearby = false;

  List<GroundModel> apply(
    List<GroundModel> source,
    DateTime now,
    LatLng? here,
  ) {
    final q = query.trim().toLowerCase();
    const distance = Distance();
    double metres(GroundModel g) => distance(here!, g.point!);
    final result = source
        .where(
          (g) =>
              g.isActive &&
              (sport == null || sport == g.sportType) &&
              (!open || g.openAt(now)) &&
              (!cheap || g.pricePerHour < 5000) &&
              (!lights || g.floodlit) &&
              (!nearby ||
                  (here != null && g.point != null && metres(g) <= 5000)) &&
              (q.isEmpty ||
                  '${g.name} ${g.location} ${g.address}'.toLowerCase().contains(
                    q,
                  )),
        )
        .toList();
    if (nearby) result.sort((a, b) => metres(a).compareTo(metres(b)));
    return result;
  }
}

// Group by projected pixels so that zooming separates adjacent venues.
// The selected venue anchors its group and remains visible in a dense area.
List<List<GroundModel>> clusterGrounds(
  List<GroundModel> items,
  Offset Function(LatLng) project,
  String? selected,
) {
  final groups = <List<GroundModel>>[];
  final cells = <(int, int), List<int>>{};
  final centres = <Offset>[];
  for (final g in [
    ...items.where((g) => g.id == selected),
    ...items.where((g) => g.id != selected),
  ]) {
    final point = g.mapPoint;
    if (point == null) continue;
    final xy = project(point);
    final x = (xy.dx / 84).floor(), y = (xy.dy / 46).floor();
    int? found;
    for (var i = x - 1; i <= x + 1 && found == null; i++) {
      for (var j = y - 1; j <= y + 1 && found == null; j++) {
        for (final k in cells[(i, j)] ?? const <int>[]) {
          final delta = centres[k] - xy;
          if (delta.dx.abs() < 84 && delta.dy.abs() < 46) {
            found = k;
            break;
          }
        }
      }
    }
    if (found == null) {
      (cells[(x, y)] ??= []).add(groups.length);
      centres.add(xy);
      groups.add([g]);
    } else {
      groups[found].add(g);
    }
  }
  return groups;
}

Uri satelliteLink(LatLng point, {required bool precise}) =>
    Uri.https('www.google.com', '/maps/@', {
      'api': '1',
      'map_action': 'map',
      'center': '${point.latitude},${point.longitude}',
      'basemap': 'satellite',
      'zoom': precise ? '19' : '14',
    });
