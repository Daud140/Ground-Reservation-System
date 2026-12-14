import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import 'core/utils/error_handler.dart';
import 'core/services/auth_http.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'core/router/app_router.dart';
import 'core/storage/local_storage_service.dart';
import 'core/config/supabase_config.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  debugPrint('GROUNDZERO: App starting...');

  // Lock the app to portrait mode to prevent layout breaks on phone rotation
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Initialize Supabase (if SUPABASE_URL & SUPABASE_ANON_KEY are provided)
  try {
    await SupabaseConfig.init();
  } catch (e) {
    final message = e is AuthException && e.code == 'gz_configuration'
        ? e.message
        : e is AuthException || e is FormatException
        ? AppErrorHandler.friendlyMessage(e)
        : 'GroundZero could not start the sign-in service. Please try again.';
    runApp(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(message),
                    FilledButton(
                      onPressed: main,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return;
  }

  // Initialize Hive storage and seed initial demo data safely
  try {
    await LocalStorageService.instance.init();
    debugPrint('GROUNDZERO: Local storage initialized');
  } catch (e, st) {
    debugPrint('GROUNDZERO: Storage init fallback: $e\n$st');
  }

  runApp(const ProviderScope(child: GroundZeroApp()));
  debugPrint('GROUNDZERO: runApp called');
}

class GroundZeroApp extends ConsumerWidget {
  const GroundZeroApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'GroundZero',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Column(
              children: [
                AuthOfflineBanner(transport: SupabaseConfig.transport),
                Expanded(child: child ?? const SizedBox.shrink()),
              ],
            ),
          ),
        );
      },
    );
  }
}

class AuthOfflineBanner extends StatelessWidget {
  const AuthOfflineBanner({super.key, required this.transport});
  final AuthHttp transport;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: transport.offline,
    builder: (context, offline, _) => !offline
        ? const SizedBox.shrink()
        : Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  const Expanded(child: Text('You’re offline.')),
                  TextButton(
                    onPressed: transport.check,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
  );
}
