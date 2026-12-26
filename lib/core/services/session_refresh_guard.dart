import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';
import '../utils/secure_log.dart';

/// Single-flight session refresh guard that prevents concurrent
/// `refreshSession()` calls from racing on Supabase's rotating
/// single-use refresh tokens (which causes `refresh_token_already_used`
/// and automatic logout on mobile devices).
class SessionRefreshGuard {
  SessionRefreshGuard._();

  static Future<Session?>? _inFlight;

  static String get _tokenKey =>
      'sb-${Uri.parse(SupabaseConfig.url).host.split('.').first}-auth-token';

  /// Persists the freshest session JSON to both standard and flutter-prefixed
  /// SharedPreferences keys so main and headless background isolates stay in sync.
  static Future<void> persistSession(Session session) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(session.toJson());
      await prefs.setString(_tokenKey, encoded);
      await prefs.setString('flutter.$_tokenKey', encoded);
    } catch (e) {
      secureLog('[SessionRefreshGuard] Failed to persist session: $e');
    }
  }

  /// Reads the freshest stored session JSON across both keys.
  static Future<String?> readStoredSessionRaw() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString(_tokenKey);
      if (raw != null && raw.trim().isNotEmpty) return raw;
      final prefixed = prefs.getString('flutter.$_tokenKey');
      if (prefixed != null && prefixed.trim().isNotEmpty) return prefixed;
    } catch (_) {}
    return null;
  }

  /// Refreshes the Supabase session safely with single-flight coalescing
  /// and immediate cross-isolate SharedPreferences persistence.
  static Future<Session?> refreshSafely(SupabaseClient client) {
    if (_inFlight != null) return _inFlight!;

    final future = () async {
      try {
        final res = await client.auth
            .refreshSession()
            .timeout(const Duration(seconds: 8));
        final fresh = res.session ?? client.auth.currentSession;
        if (fresh != null) {
          await persistSession(fresh);
        }
        return fresh;
      } on AuthException catch (e) {
        final msg = e.message.toLowerCase();
        // If another isolate rotated the token first, reload SharedPreferences and recover once
        if (msg.contains('already used') || msg.contains('invalid refresh token')) {
          final latestRaw = await readStoredSessionRaw();
          if (latestRaw != null) {
            try {
              final recovered = await client.auth.recoverSession(latestRaw);
              if (recovered.session != null && !recovered.session!.isExpired) {
                secureLog('[SessionRefreshGuard] Recovered rotated session from shared prefs');
                return recovered.session;
              }
            } catch (_) {}
          }
        }
        rethrow;
      } finally {
        _inFlight = null;
      }
    }();

    _inFlight = future;
    return future;
  }
}
