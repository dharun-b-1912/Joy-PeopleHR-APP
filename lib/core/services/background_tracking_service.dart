// Joy PeopleHR — Enterprise Background GPS Tracking Service Bridge
// ============================================================================
// Provides a clean, stable interface for background shift tracking state.
// Combines:
// 1. GeolocatorLocationService (Android Foreground Service while app alive)
// 2. WorkManager periodic headless isolate task (every 15 min) so live GPS
//    pings continue during checked-in shift hours even if the app is
//    minimized or completely closed/swiped from Recents.
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import '../config/supabase_config.dart';
import '../utils/secure_log.dart';

const String _kPrefBgTrackingActive = 'sp_bg_tracking_active_v1';
const String _kPrefBgTrackingEmpId = 'sp_bg_tracking_emp_id_v1';
const String _kPrefBgTrackingOrgId = 'sp_bg_tracking_org_id_v1';
const String _kPrefBgTrackingEmpName = 'sp_bg_tracking_emp_name_v1';
const String _kPrefBgTrackingEmpCode = 'sp_bg_tracking_emp_code_v1';
const String _kPrefBgTrackingCumDist = 'sp_bg_tracking_cum_dist_v1';

const String _kWorkManagerTaskName = 'joy_bg_shift_ping';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      if (!SupabaseConfig.isConfigured) return true;

      final prefs = await SharedPreferences.getInstance();
      final isActive = prefs.getBool(_kPrefBgTrackingActive) ?? false;
      if (!isActive) return true;

      final empId = prefs.getString(_kPrefBgTrackingEmpId) ?? '';
      final orgId = prefs.getString(_kPrefBgTrackingOrgId) ?? '';
      if (empId.isEmpty || orgId.isEmpty) return true;

      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) {
        return true;
      }
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return true;

      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 12),
          ),
        );
      } catch (_) {
        try {
          pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 10),
            ),
          );
        } catch (_) {
          pos = await Geolocator.getLastKnownPosition();
        }
      }

      if (pos == null || pos.isMocked || pos.accuracy > 250.0) {
        return true;
      }
      final isGooglePlex = (pos.latitude >= 37.41 && pos.latitude <= 37.43) &&
          (pos.longitude >= -122.09 && pos.longitude <= -122.07);
      if (isGooglePlex) return true;

      // Resolve persisted Supabase session token (refreshing if expired)
      final hostPrefix = Uri.parse(SupabaseConfig.url).host.split('.').first;
      final tokenKey = 'sb-$hostPrefix-auth-token';
      final rawSession = prefs.getString(tokenKey);
      if (rawSession == null || rawSession.trim().isEmpty) return true;

      Map<String, dynamic>? sessionMap;
      try {
        sessionMap = jsonDecode(rawSession) as Map<String, dynamic>;
      } catch (_) {
        return true;
      }

      String? accessToken = sessionMap['access_token']?.toString();
      final refreshToken = sessionMap['refresh_token']?.toString();
      final expiresAt = (sessionMap['expires_at'] as num?)?.toInt() ?? 0;
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      if ((accessToken == null || expiresAt <= nowSec + 60) &&
          refreshToken != null &&
          refreshToken.isNotEmpty) {
        try {
          final refreshRes = await http.post(
            Uri.parse('${SupabaseConfig.url}/auth/v1/token?grant_type=refresh_token'),
            headers: {
              'apikey': SupabaseConfig.anonKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'refresh_token': refreshToken}),
          );
          if (refreshRes.statusCode >= 200 && refreshRes.statusCode < 300) {
            final refreshed = jsonDecode(refreshRes.body) as Map<String, dynamic>;
            if (refreshed['access_token'] != null) {
              accessToken = refreshed['access_token'].toString();
              await prefs.setString(tokenKey, jsonEncode(refreshed));
            }
          }
        } catch (_) {}
      }

      if (accessToken == null || accessToken.isEmpty) return true;

      int? batteryLevel;
      bool isCharging = false;
      try {
        final battery = Battery();
        batteryLevel = await battery.batteryLevel;
        final state = await battery.batteryState;
        isCharging = (state == BatteryState.charging || state == BatteryState.full);
      } catch (_) {}

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final double rawSpeed = pos.speed > 0 ? pos.speed : 0.0;
      final bool isMoving = rawSpeed >= 0.75;

      await http.post(
        Uri.parse('${SupabaseConfig.url}/rest/v1/employee_live_locations?on_conflict=organization_id,employee_id'),
        headers: {
          'apikey': SupabaseConfig.anonKey,
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
          'Prefer': 'resolution=merge-duplicates',
        },
        body: jsonEncode({
          'organization_id': orgId,
          'employee_id': empId,
          'latitude': pos.latitude,
          'longitude': pos.longitude,
          'accuracy': pos.accuracy,
          'speed': rawSpeed,
          'battery_level': batteryLevel,
          'is_charging': isCharging,
          'is_moving': isMoving,
          'status': isMoving ? 'moving' : 'on_duty',
          'last_pinged_at': nowIso,
          'updated_at': nowIso,
        }),
      );
    } catch (_) {
      // Never crash background WorkManager isolate
    }
    return true;
  });
}

class BackgroundTrackingService {
  static final BackgroundTrackingService instance = BackgroundTrackingService._internal();
  BackgroundTrackingService._internal();

  bool _isConfigured = false;

  /// Initializes the background service state and registers the headless WorkManager dispatcher.
  Future<void> initialize() async {
    if (_isConfigured || kIsWeb) return;
    _isConfigured = true;
    try {
      await Workmanager().initialize(callbackDispatcher);
      secureLog('[BackgroundTracking] WorkManager & Native Geolocator Bridge initialized');
    } catch (e) {
      secureLog('[BackgroundTracking] WorkManager init notice: $e');
    }
  }

  /// Records active shift tracking parameters and schedules periodic closed-app GPS pings.
  Future<void> start({
    required String employeeId,
    required String organizationId,
    required String employeeName,
    required String employeeCode,
  }) async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kPrefBgTrackingActive, true);
      await prefs.setString(_kPrefBgTrackingEmpId, employeeId);
      await prefs.setString(_kPrefBgTrackingOrgId, organizationId);
      await prefs.setString(_kPrefBgTrackingEmpName, employeeName);
      await prefs.setString(_kPrefBgTrackingEmpCode, employeeCode);
      await Workmanager().registerPeriodicTask(
        _kWorkManagerTaskName,
        _kWorkManagerTaskName,
        frequency: const Duration(minutes: 15),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        constraints: Constraints(networkType: NetworkType.connected),
      );
      secureLog('[BackgroundTracking] Active tracking + 15m WorkManager task registered for $employeeName ($employeeCode)');
    } catch (e) {
      secureLog('[BackgroundTracking] start notice: $e');
    }
  }

  /// Clears active tracking state and cancels background WorkManager tasks on checkout.
  Future<void> stop() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kPrefBgTrackingActive, false);
      await prefs.setDouble(_kPrefBgTrackingCumDist, 0.0);
      await Workmanager().cancelByUniqueName(_kWorkManagerTaskName);
      secureLog('[BackgroundTracking] Active tracking state and WorkManager task stopped');
    } catch (e) {
      secureLog('[BackgroundTracking] stop notice: $e');
    }
  }
}
