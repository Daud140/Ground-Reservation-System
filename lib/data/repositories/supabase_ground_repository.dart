import '../../core/utils/error_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/supabase_config.dart';
import '../../features/customer/models/ground_model.dart';
import '../../features/customer/models/venue_point.dart';
import 'ground_repository.dart';

/// Supabase PostgreSQL implementation of GroundRepository.
class SupabaseGroundRepository implements GroundRepository {
  SupabaseClient get _client => SupabaseConfig.client;

  GroundModel _mapGroundRow(Map<String, dynamic> row) {
    final rawImages = (row['ground_images'] as List<dynamic>?) ?? [];
    final sortedImages = List<Map<String, dynamic>>.from(rawImages)
      ..sort((a, b) =>
          ((a['display_order'] as num?) ?? 0).compareTo((b['display_order'] as num?) ?? 0));
    final imageUrls = sortedImages
        .map((img) => img['image_url'] as String)
        .where((url) => url.isNotEmpty)
        .toList();

    return GroundModel(
      id: row['id'] as String,
      ownerId: row['owner_id'] as String,
      name: row['name'] as String,
      sportType: SportType.values.firstWhere(
        (s) => s.name == row['sport_type'],
        orElse: () => SportType.futsal,
      ),
      location: row['location'] as String,
      address: row['address'] as String,
      point: VenuePoint.read(row),
      hours:GroundModel.parseHours(row['ground_operating_hours']),
      pricePerHour: (row['price_per_hour'] as num).toDouble(),
      rating: (row['rating'] as num?)?.toDouble() ?? 0.0,
      reviewsCount: (row['reviews_count'] as num?)?.toInt() ?? 0,
      openTime: row['open_time'] as String? ?? '08:00',
      closeTime: row['close_time'] as String? ?? '23:00',
      facilities: List<String>.from(row['facilities'] ?? const []),
      images: imageUrls,
      description: row['description'] as String? ?? '',
      isActive: row['is_active'] as bool? ?? true,
      surfaceType: row['surface_type'] as String? ?? 'Artificial Grass 50mm',
      weekdayOpen: row['weekday_open'] as bool? ?? true,
      weekendOpen: row['weekend_open'] as bool? ?? true,
      peakHourSurcharge: row['peak_hour_surcharge'] as bool? ?? true,
    );
  }

  Future<List<GroundModel>> exploreGrounds() async {
    try {
      final rows=await _client.from('grounds')
        .select('*, ground_images(image_url, display_order), ground_operating_hours(weekday,opens_at,closes_at,is_closed)')
        .eq('is_active',true).eq('status','approved').order('rating',ascending:false);
      return rows.map(_mapGroundRow).toList();
    } on PostgrestException catch(e) {
      if(!const {'PGRST200','42703','42P01','42501'}.contains(e.code)) rethrow;
      return getAllGrounds();
    }
  }

  @override
  Future<List<GroundModel>> getAllGrounds() async {
    try {
      final rows = await _client
          .from('grounds')
          .select('*, ground_images(image_url, display_order)')
          .eq('is_active', true)
          .order('rating', ascending: false);

      return List<Map<String, dynamic>>.from(rows).map(_mapGroundRow).toList();
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to load grounds: ${e.message}');
    } catch (_) {
      throw Exception('Unable to load grounds. Please check your internet connection.');
    }
  }

  @override
  Future<List<GroundModel>> getGroundsByOwner(String ownerId) async {
    try {
      final rows = await _client
          .from('grounds')
          .select('*, ground_images(image_url, display_order)')
          .eq('owner_id', ownerId)
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(rows).map(_mapGroundRow).toList();
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to load your grounds: ${e.message}');
    }
  }

  @override
  Future<GroundModel?> getGroundById(String id) async {
    try {
      final row = await _client
          .from('grounds')
          .select('*, ground_images(image_url, display_order)')
          .eq('id', id)
          .maybeSingle();

      if (row == null) return null;
      return _mapGroundRow(row);
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to load ground details: ${e.message}');
    }
  }

  @override
  Future<GroundModel> addGround(GroundModel ground) async {
    try {
      final inserted = await _client
          .from('grounds')
          .insert({
            'owner_id': ground.ownerId,
            if(ground.point!=null)'location_point':'SRID=4326;POINT(${ground.point!.longitude} ${ground.point!.latitude})',
            'name': ground.name,
            'sport_type': ground.sportType.name,
            'location': ground.location,
            'address': ground.address,
            'surface_type': ground.surfaceType,
            'price_per_hour': ground.pricePerHour,
            'open_time': ground.openTime,
            'close_time': ground.closeTime,
            'facilities': ground.facilities,
            'description': ground.description,
            'is_active': ground.isActive,
            'weekday_open': ground.weekdayOpen,
            'weekend_open': ground.weekendOpen,
            'peak_hour_surcharge': ground.peakHourSurcharge,
          })
          .select('id')
          .single();

      final newGroundId = inserted['id'] as String;
      for (var i = 0; i < ground.images.length; i++) {
        await _client.from('ground_images').insert({
          'ground_id': newGroundId,
          'image_url': ground.images[i],
          'display_order': i,
        });
      }
      return ground.copyWith(id: newGroundId);
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to add ground: ${e.message}');
    }
  }

  @override
  Future<void> updateGround(GroundModel ground) async {
    try {
      await _client
          .from('grounds')
          .update({
            'name': ground.name,
            if(ground.point!=null)'location_point':'SRID=4326;POINT(${ground.point!.longitude} ${ground.point!.latitude})',
            'sport_type': ground.sportType.name,
            'location': ground.location,
            'address': ground.address,
            'surface_type': ground.surfaceType,
            'price_per_hour': ground.pricePerHour,
            'open_time': ground.openTime,
            'close_time': ground.closeTime,
            'facilities': ground.facilities,
            'description': ground.description,
            'is_active': ground.isActive,
            'weekday_open': ground.weekdayOpen,
            'weekend_open': ground.weekendOpen,
            'peak_hour_surcharge': ground.peakHourSurcharge,
          })
          .eq('id', ground.id);
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to update ground: ${e.message}');
    }
  }

  @override
  Future<void> deleteGround(String id) async {
    try {
      await _client.from('grounds').delete().eq('id', id);
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to delete ground: ${e.message}');
    }
  }

  @override
  Future<List<GroundModel>> searchGrounds({
    String? query,
    SportType? sportType,
    double? maxPrice,
    double? minRating,
  }) async {
    try {
      var builder = _client
          .from('grounds')
          .select('*, ground_images(image_url, display_order)')
          .eq('is_active', true);

      if (sportType != null) {
        builder = builder.eq('sport_type', sportType.name);
      }
      if (maxPrice != null) {
        builder = builder.lte('price_per_hour', maxPrice);
      }
      if (minRating != null) {
        builder = builder.gte('rating', minRating);
      }
      if (query != null && query.trim().isNotEmpty) {
        final q = query.trim();
        builder = builder.or('name.ilike.%$q%,location.ilike.%$q%');
      }

      final rows = await builder.order('rating', ascending: false);
      return List<Map<String, dynamic>>.from(rows).map(_mapGroundRow).toList();
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Search failed: ${e.message}');
    }
  }

  @override
  Future<List<String>> getFavoriteGroundIds() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];
    final rows = await _client
        .from('favorites')
        .select('ground_id')
        .eq('user_id', user.id);
    return List<Map<String, dynamic>>.from(rows)
        .map((r) => r['ground_id'] as String)
        .toList();
  }

  @override
  Future<bool> toggleFavorite(String groundId) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw Exception('Please sign in to save favorite grounds.');
    }

    final existing = await _client
        .from('favorites')
        .select('ground_id')
        .eq('user_id', user.id)
        .eq('ground_id', groundId)
        .maybeSingle();

    if (existing != null) {
      await _client
          .from('favorites')
          .delete()
          .eq('user_id', user.id)
          .eq('ground_id', groundId);
      return false;
    } else {
      await _client.from('favorites').insert({
        'user_id': user.id,
        'ground_id': groundId,
      });
      return true;
    }
  }

  @override
  Future<void> addGroundImage(String groundId, String imageUrl) async {
    try {
      final existing = await _client
          .from('ground_images')
          .select('id')
          .eq('ground_id', groundId);
      final order = (existing as List).length;
      await _client.from('ground_images').insert({
        'ground_id': groundId,
        'image_url': imageUrl,
        'display_order': order,
      });
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to save ground image: ${e.message}');
    }
  }
}
