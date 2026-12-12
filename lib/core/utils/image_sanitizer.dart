import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// Strips EXIF/GPS metadata, resizes oversized images, and compresses to JPEG
/// (or PNG if requested) under the 5 MB Supabase Storage limit.
class ImageSanitizer {
  ImageSanitizer._();

  static const int maxBytes = 5 * 1024 * 1024; // 5 MB
  static const int maxDimension = 1600;

  static Uint8List sanitizeToJpeg(
    Uint8List rawBytes, {
    int quality = 82,
  }) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      throw Exception('Selected file is not a valid JPEG, PNG, or WebP image.');
    }

    // Resize if larger than maxDimension while preserving aspect ratio
    img.Image processed = decoded;
    if (decoded.width > maxDimension || decoded.height > maxDimension) {
      processed = decoded.width >= decoded.height
          ? img.copyResize(decoded, width: maxDimension)
          : img.copyResize(decoded, height: maxDimension);
    }

    // Re-encoding strips all EXIF/GPS/camera metadata
    var encoded = Uint8List.fromList(img.encodeJpg(processed, quality: quality));
    if (encoded.length > maxBytes) {
      encoded = Uint8List.fromList(img.encodeJpg(processed, quality: 65));
    }
    if (encoded.length > maxBytes) {
      throw Exception('Image exceeds the 5 MB limit even after compression.');
    }
    return encoded;
  }
}
