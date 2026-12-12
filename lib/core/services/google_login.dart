import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

class GoogleLogin {
  // Public OAuth audience for GroundZero. The client secret stays in Supabase.
  static const webId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '794170397558-8co4lg5m614nputpv3fvh53d16jskqeg.apps.googleusercontent.com',
  );
  static const iosId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  static Future<void>? _initialization;

  static Future<String> idToken() async {
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    if (kIsWeb || (!ios && defaultTargetPlatform != TargetPlatform.android)) {
      throw Exception(
        'Use Google sign-in on Android or iOS, or sign in with email here.',
      );
    }
    if (!webId.endsWith('.apps.googleusercontent.com') ||
        (ios && iosId.isEmpty)) {
      throw Exception(
        'Google sign-in is not configured for this build. Use email for now.',
      );
    }
    final google = GoogleSignIn.instance;
    try {
      await (_initialization ??= google.initialize(
        serverClientId: webId,
        clientId: ios ? iosId : null,
      ));
    } catch (_) {
      _initialization = null;
      throw Exception(
        'Google sign-in could not start. Try again or use email.',
      );
    }
    try {
      final account = await google.authenticate();
      final token = account.authentication.idToken;
      if (token == null || token.isEmpty) {
        throw Exception('Google could not verify this account. Try again.');
      }
      return token;
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw Exception('Google sign-in cancelled. You can try again.');
      }
      if (error.code == GoogleSignInExceptionCode.clientConfigurationError) {
        throw Exception(
          'Google sign-in is not configured for this build. Use email for now.',
        );
      }
      throw Exception(
        'Google sign-in failed. Check your internet connection and try again.',
      );
    }
  }
}
