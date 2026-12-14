import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

/// Ground coordinates are optional. Never substitute a sector centre on write.
abstract final class VenuePoint {
  static LatLng? parse(Object? latitude, Object? longitude) {
    final lat = double.tryParse('$latitude'),
        lon = double.tryParse('$longitude');
    if (lat == null ||
        lon == null ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 85.05112878 ||
        lon.abs() > 180 ||
        lat == 0 && lon == 0) {
      return null;
    }
    return LatLng(lat, lon);
  }

  static LatLng? read(Map<String, dynamic> row) {
    final point = row['location_point'];
    if (point is Map && point['type'] == 'Point') {
      final xy = point['coordinates'];
      if (xy is List && xy.length >= 2) return parse(xy[1], xy[0]);
    }
    if (point is String) {
      final wkt = RegExp(
        r'^(?:SRID=4326;)?POINT\s*\(\s*([-\d.]+)\s+([-\d.]+)\s*\)$',
        caseSensitive: false,
      ).firstMatch(point.trim());
      if (wkt != null) return parse(wkt[2], wkt[1]);
      // PostgREST may serialize a geography point as hexadecimal EWKB.
      final hex = point.replaceFirst(RegExp(r'^\\x'), '');
      if ((hex.length == 42 || hex.length == 50) &&
          RegExp(r'^[a-fA-F0-9]+$').hasMatch(hex)) {
        final bytes = Uint8List.fromList([
          for (var i = 0; i < hex.length; i += 2)
            int.parse(hex.substring(i, i + 2), radix: 16),
        ]);
        if (bytes[0] > 1) return null;
        final order = bytes[0] == 1 ? Endian.little : Endian.big;
        final data = ByteData.sublistView(bytes);
        final type = data.getUint32(1, order);
        final offset = type == 0x20000001 ? 9 : 5;
        if ((type == 1 || type == 0x20000001) &&
            bytes.length == offset + 16 &&
            (offset == 5 || data.getUint32(5, order) == 4326)) {
          return parse(
            data.getFloat64(offset + 8, order),
            data.getFloat64(offset, order),
          );
        }
      }
    }
    return parse(row['latitude'] ?? row['lat'], row['longitude'] ?? row['lng']);
  }
}
