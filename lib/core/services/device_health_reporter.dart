import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';
import '../utils/secure_log.dart';
import 'app_version_service.dart';

/// Reports lightweight device location-tracking health flags to Supabase
/// so HR/Admin can distinguish GPS Off, Permission Denied, Battery Saver,
/// Network Offline, and App Not Installed on the Live Shift Radar.
class DeviceHealthReporter {
  DeviceHealthReporter._();

  static Future<void> report({
    required String organizationId,
    required String employeeId,
    bool? gpsEnabledOverride,
    String? permissionOverride,
  }) async {
    if (kIsWeb || !SupabaseConfig.isConfigured) return;
    if (organizationId.isEmpty || employeeId.isEmpty) return;

    try {
      final gpsEnabled = gpsEnabledOverride ?? await Geolocator.isLocationServiceEnabled();
      String permLabel = permissionOverride ?? 'unknown';
      if (permissionOverride == null) {
        final perm = await Geolocator.checkPermission();
        switch (perm) {
          case LocationPermission.always:
            permLabel = 'always';
            break;
          case LocationPermission.whileInUse:
            permLabel = 'whileInUse';
            break;
          case LocationPermission.deniedForever:
            permLabel = 'deniedForever';
            break;
          case LocationPermission.denied:
          case LocationPermission.unableToDetermine:
            permLabel = 'denied';
            break;
        }
      }

      bool batteryUnrestricted = false;
      try {
        batteryUnrestricted = await Permission.ignoreBatteryOptimizations.isGranted;
      } catch (_) {}

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final appVer = AppVersionService.instance.displayVersion;

      // Update only health diagnostic columns — never overwrite real GPS coordinates!
      await Supabase.instance.client
          .from('employee_live_locations')
          .update({
            'gps_enabled': gpsEnabled,
            'location_permission': permLabel,
            'battery_unrestricted': batteryUnrestricted,
            if (appVer.isNotEmpty) 'app_version': appVer,
            'health_updated_at': nowIso,
          })
          .eq('organization_id', organizationId)
          .eq('employee_id', employeeId);
    } catch (e) {
      secureLog('[DeviceHealthReporter] report skipped: $e');
    }
  }
}
