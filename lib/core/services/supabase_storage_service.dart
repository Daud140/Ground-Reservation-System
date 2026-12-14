import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';
import '../utils/image_sanitizer.dart';

/// Handles image uploads and public URL retrieval from Supabase Storage.
class SupabaseStorageService {
  SupabaseStorageService._();
  static final SupabaseStorageService instance = SupabaseStorageService._();

  static const String avatarsBucket = 'avatars';
  static const String groundImagesBucket = 'ground-images';

  SupabaseClient get _client => SupabaseConfig.client;

  /// Uploads a user's profile avatar to `avatars/<userId>/avatar_<ts>.<ext>`
  /// and returns the public URL.
  Future<String> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    String fileExtension = 'jpg',
  }) async {
    final cleanBytes = ImageSanitizer.sanitizeToJpeg(bytes);
    final path = '$userId/avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';

    try {
      await _client.storage.from(avatarsBucket).uploadBinary(
            path,
            cleanBytes,
            fileOptions: const FileOptions(
              contentType: 'image/jpeg',
              upsert: true,
            ),
          );
      return _client.storage.from(avatarsBucket).getPublicUrl(path);
    } on StorageException catch (e) {
      throw Exception('Failed to upload profile photo: ${e.message}');
    } catch (_) {
      throw Exception('Unable to upload profile photo. Please try again.');
    }
  }

  /// Uploads a ground photo to `ground-images/<groundId>/<ts>.<ext>`
  /// and returns the public URL.
  Future<String> uploadGroundImage({
    required String groundId,
    required Uint8List bytes,
    String fileExtension = 'jpg',
  }) async {
    final cleanBytes = ImageSanitizer.sanitizeToJpeg(bytes);
    final path = '$groundId/${DateTime.now().millisecondsSinceEpoch}.jpg';

    try {
      await _client.storage.from(groundImagesBucket).uploadBinary(
            path,
            cleanBytes,
            fileOptions: const FileOptions(
              contentType: 'image/jpeg',
              upsert: false,
            ),
          );
      return _client.storage.from(groundImagesBucket).getPublicUrl(path);
    } on StorageException catch (e) {
      throw Exception('Failed to upload ground photo: ${e.message}');
    } catch (_) {
      throw Exception('Unable to upload ground photo. Please try again.');
    }
  }
}
