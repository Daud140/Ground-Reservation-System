import '../services/auth_http.dart';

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
  static String get projectUrl => url.trim().replaceFirst(RegExp(r'/$'), '');
  static final transport = AuthHttp(Uri.parse(projectUrl));

  /// True when both SUPABASE_URL and SUPABASE_ANON_KEY are provided.
  static bool get isConfigured =>
      url.trim().isNotEmpty && anonKey.trim().isNotEmpty;

  /// True once Supabase.initialize() has completed successfully.
  static bool get isReady => _initialized;

  /// Safe accessor for the initialized SupabaseClient.
  static SupabaseClient get client => Supabase.instance.client;

  static String? configurationIssue(
    String endpoint,
    String key, {
    required bool android,
  }) {
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path.isNotEmpty && uri.path != '/') {
      return 'GroundZero needs a valid Supabase project URL. Contact support.';
    }
    final loopback = const {'localhost', '127.0.0.1', '::1'}.contains(uri.host);
    if (android && loopback) {
      return 'This Android build points to the device itself. Use the hosted project URL or an emulator-accessible development server.';
    }
    if (uri.scheme != 'https' &&
        !(kDebugMode && !android && loopback && uri.scheme == 'http')) {
      return 'GroundZero needs a secure HTTPS connection to its sign-in service. Contact support.';
    }
    if (key.trim().isEmpty || key.trim().startsWith('sb_secret_')) {
      return 'GroundZero needs a public sign-in key. Contact support.';
    }
    return null;
  }

  /// Initializes Supabase if credentials are configured.
  /// Returns true if initialized, false if running in offline mock mode.
  static Future<bool> init() async {
    if (url.trim().isEmpty && anonKey.trim().isEmpty) {
      debugPrint(
        'GROUNDZERO: SUPABASE_URL / SUPABASE_ANON_KEY not provided. '
        'Running in offline Hive/Mock mode.',
      );
      return false;
    }

    if (_initialized) return true;

    final issue = configurationIssue(
      url,
      anonKey,
      android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
    );
    if (issue != null) throw AuthException(issue, code: 'gz_configuration');

    await Supabase.initialize(
      url: projectUrl,
      publishableKey: anonKey.trim(),
      httpClient: transport,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureSupabaseStorage(),
      ),
    );
    _initialized = true;
    debugPrint('GROUNDZERO: Supabase initialized');
    return true;
  }
}
