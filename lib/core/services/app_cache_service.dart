import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/secure_log.dart';

/// Lightweight Stale-While-Revalidate (SWR) local cache backed by SharedPreferences.
/// Keeps employee identity and today's attendance snapshot available instantaneously
/// (<5ms) on slow mobile networks (e.g. 0.3 KB/s) without extra server cost.
class AppCacheService {
  static const String _identityPrefix = 'joy_identity_cache_v1_';
  static const String _attendancePrefix = 'joy_att_today_v1_';

  static Future<void> saveIdentityCache({
    required String authUid,
    required Map<String, dynamic> empRecord,
    required String role,
  }) async {
    if (authUid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'empRecord': empRecord,
        'role': role,
        'cachedAt': DateTime.now().toIso8601String(),
      });
      await prefs.setString('$_identityPrefix$authUid', payload);
    } catch (e) {
      secureLog('[AppCache] saveIdentityCache notice: $e');
    }
  }

  static Future<({Map<String, dynamic> empRecord, String role})?> getIdentityCache(
    String authUid,
  ) async {
    if (authUid.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_identityPrefix$authUid');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final emp = decoded['empRecord'];
      if (emp is Map<String, dynamic>) {
        return (
          empRecord: Map<String, dynamic>.from(emp),
          role: (decoded['role']?.toString() ?? 'EMPLOYEE'),
        );
      }
    } catch (e) {
      secureLog('[AppCache] getIdentityCache notice: $e');
    }
    return null;
  }

  static Future<void> saveAttendanceSnapshot({
    required String employeeUuid,
    required String dateStr,
    required Map<String, dynamic> snapshot,
  }) async {
    if (employeeUuid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_attendancePrefix${employeeUuid}_$dateStr',
        jsonEncode({
          'snapshot': snapshot,
          'cachedAt': DateTime.now().toIso8601String(),
        }),
      );
    } catch (e) {
      secureLog('[AppCache] saveAttendanceSnapshot notice: $e');
    }
  }

  static Future<Map<String, dynamic>?> getAttendanceSnapshot({
    required String employeeUuid,
    required String dateStr,
  }) async {
    if (employeeUuid.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_attendancePrefix${employeeUuid}_$dateStr');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final snap = decoded['snapshot'];
      if (snap is Map<String, dynamic>) {
        return Map<String, dynamic>.from(snap);
      }
    } catch (e) {
      secureLog('[AppCache] getAttendanceSnapshot notice: $e');
    }
    return null;
  }
}
