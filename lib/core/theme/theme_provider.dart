import '../../features/auth/providers/auth_provider.dart';
import '../config/supabase_config.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../storage/hive_boxes.dart';

class ThemeNotifier extends Notifier<ThemeMode> {
  int _revision = 0;
  late String _key;
  String? _remote;
  Future<void> _queue = Future.value();
  @override
  ThemeMode build() {
    final user = ref.watch(authProvider.select((a) => a.user));
    _key = 'theme.${user?.id ?? "guest"}';
    _remote =
        user != null &&
            !user.isDemo &&
            SupabaseConfig.isReady &&
            SupabaseConfig.client.auth.currentUser?.id == user.id
        ? user.id
        : null;
    final revision = ++_revision;
    ref.onDispose(() => _revision++);
    final uid = _remote;
    if (uid != null) Future.microtask(() => _restore(uid, revision));
    try {
      final saved = Hive.box(HiveBoxes.settingsBox).get(_key);
      return ThemeMode.values.byName(saved);
    } catch (_) {
      return ThemeMode.system;
    }
  }

  Future<void> _restore(String uid, int revision) async {
    try {
      await _queue;
      if (revision != _revision) return;
      final data = await SupabaseConfig.client
          .from('user_flags')
          .select('theme_mode')
          .eq('user_id', uid)
          .single();
      if (revision != _revision) return;
      state = ThemeMode.values.byName(data['theme_mode']);
      await _cache(state);
    } catch (_) {}
  }

  Future<void> _cache(ThemeMode mode) async {
    try {
      await Hive.box(HiveBoxes.settingsBox).put(_key, mode.name);
    } catch (_) {}
  }

  void toggleTheme() =>
      setTheme(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
  void setTheme(ThemeMode mode) {
    _revision++;
    state = mode;
    _cache(mode);
    final uid = _remote;
    if (uid == null) return;
    _queue = _queue.then((_) async {
      try {
        if (SupabaseConfig.client.auth.currentUser?.id == uid) {
          await SupabaseConfig.client.rpc(
            'save_theme_mode',
            params: {'p_mode': mode.name},
          );
        }
      } catch (_) {}
    });
  }
}

final themeProvider = NotifierProvider<ThemeNotifier, ThemeMode>(
  ThemeNotifier.new,
);
