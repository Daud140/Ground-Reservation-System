import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'secure_supabase_storage.dart';

/// Centralized Supabase configuration.
///
/// Pass credentials at build/run time using:
/// `flutter run --dart-define=SUPABASE_URL=https://YOUR_REF.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY`
class SupabaseConfig {
  SupabaseConfig._();

  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://qkjmzxxgezhmvdmjgmae.supabase.co',
  );

  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_-6pGhRQozjEa_OEZ5gdZnQ_qcnEwVm7',
  );

  static bool _initialized = false;

  /// True when both SUPABASE_URL and SUPABASE_ANON_KEY are provided.
  static bool get isConfigured => url.trim().isNotEmpty && anonKey.trim().isNotEmpty;

  /// True once Supabase.initialize() has completed successfully.
  static bool get isReady => _initialized;

  /// Safe accessor for the initialized SupabaseClient.
  static SupabaseClient get client => Supabase.instance.client;

  /// Initializes Supabase if credentials are configured.
  /// Returns true if initialized, false if running in offline mock mode.
  static Future<bool> init() async {
    if (!isConfigured) {
      debugPrint(
        'GROUNDZERO: SUPABASE_URL / SUPABASE_ANON_KEY not provided. '
        'Running in offline Hive/Mock mode.',
      );
      return false;
    }

    if (_initialized) return true;

    await Supabase.initialize(
      url: url.trim(),
      publishableKey: anonKey.trim(),
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureSupabaseStorage(),
      ),
    );
    _initialized = true;
    debugPrint('GROUNDZERO: Supabase initialized ($url)');
    return true;
  }
}
