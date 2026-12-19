import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';
import '../utils/secure_log.dart';
import 'user_service.dart';

/// TenantEntitlementService
///
/// Fetches and caches organization-level plan & add-on entitlements from
/// Supabase (`organizations` + `organization_addon_entitlements`) so mobile
/// modules (Fleet & Shift Tracking, JOY FaceAttend, LMS, Vendor) stay strictly
/// synchronized with the tenant's subscription and platform exclusions.
class TenantEntitlementService extends ChangeNotifier {
  static final TenantEntitlementService instance =
      TenantEntitlementService._internal();
  TenantEntitlementService._internal();

  static const String _kCachePrefix = 'sp_tenant_entitlements_v1_';

  String? _loadedOrgId;
  String _plan = 'Professional';
  bool _mobilePunchEnabled = true;
  String _attendanceMode = 'HYBRID';
  Map<String, bool> _addons = {};
  Future<void>? _inFlight;

  String get plan => _plan;
  bool get mobilePunchEnabled =>
      _mobilePunchEnabled && _attendanceMode.toUpperCase() != 'BIOMETRIC_ONLY';
  String get attendanceMode => _attendanceMode;

  bool isAddonEnabled(String key, {bool defaultValue = true}) {
    final normalized = key.trim().toLowerCase();
    if (_addons.containsKey(normalized)) {
      return _addons[normalized]!;
    }
    return defaultValue;
  }

  /// Fleet & live shift route tracking (Shift Route & Live Fleet Radar, Locations trail)
  bool get isFleetTrackingEnabled {
    if (_addons['fleet_tracking'] == false || _addons['shift_tracking'] == false) {
      return false;
    }
    if (_addons['fleet_tracking'] == true || _addons['shift_tracking'] == true) {
      return true;
    }
    final p = _plan.trim().toLowerCase();
    return p == 'enterprise' || p == 'business';
  }

  /// JOY FaceAttend AI biometrics add-on
  bool get isFaceAttendEnabled {
    if (_addons.containsKey('face_attend')) {
      return _addons['face_attend']!;
    }
    return false;
  }

  /// Learning & Development (LMS)
  bool get isLmsEnabled {
    if (_addons['lms'] == false || _addons['lms_learning'] == false) {
      return false;
    }
    if (_addons['lms'] == true || _addons['lms_learning'] == true) {
      return true;
    }
    final p = _plan.trim().toLowerCase();
    return p == 'enterprise' || p == 'business';
  }

  /// Vendor & Procurement Governance
  bool get isVendorEnabled {
    if (_addons['vendor_management'] == false ||
        _addons['vendor_governance'] == false ||
        _addons['client_billing'] == false) {
      return false;
    }
    if (_addons['vendor_management'] == true || _addons['vendor_governance'] == true) {
      return true;
    }
    return _plan.trim().toLowerCase() == 'enterprise';
  }

  String _resolveOrgId([String? explicitOrgId]) {
    if (explicitOrgId != null && explicitOrgId.trim().isNotEmpty) {
      return explicitOrgId.trim();
    }
    final user = UserService.instance.currentUser;
    if (user.organizationId != null && user.organizationId!.trim().isNotEmpty) {
      return user.organizationId!.trim();
    }
    if (user.companyId.trim().isNotEmpty) {
      return user.companyId.trim();
    }
    return '';
  }

  Future<void> loadCached([String? explicitOrgId]) async {
    final orgId = _resolveOrgId(explicitOrgId);
    if (orgId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_kCachePrefix$orgId');
      if (raw == null || raw.trim().isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _loadedOrgId = orgId;
      _plan = (map['plan'] ?? 'Professional').toString();
      _mobilePunchEnabled = map['mobile_punch_enabled'] != false;
      _attendanceMode = (map['attendance_mode'] ?? 'HYBRID').toString();
      final rawAddons = map['addons'] as Map<String, dynamic>? ?? {};
      _addons = rawAddons.map((k, v) => MapEntry(k.toLowerCase(), v == true));
      notifyListeners();
    } catch (_) {}
  }

  Future<void> syncFromSupabase({String? organizationId, bool forceRefresh = false}) async {
    final orgId = _resolveOrgId(organizationId);
    if (orgId.isEmpty || !SupabaseConfig.isConfigured) return;

    if (!forceRefresh && _loadedOrgId == orgId && _addons.isNotEmpty) {
      return;
    }
    if (_inFlight != null) {
      await _inFlight;
      if (_loadedOrgId == orgId) return;
    }

    final future = () async {
      await loadCached(orgId);
      try {
        final client = Supabase.instance.client;
        final orgRow = await client
            .from('organizations')
            .select('plan, mobile_punch_enabled, attendance_mode')
            .eq('id', orgId)
            .maybeSingle();
        final entRows = await client
            .from('organization_addon_entitlements')
            .select('addon_key, is_enabled')
            .eq('organization_id', orgId);

        if (orgRow != null) {
          _plan = (orgRow['plan'] ?? _plan).toString();
          _mobilePunchEnabled = orgRow['mobile_punch_enabled'] != false;
          _attendanceMode = (orgRow['attendance_mode'] ?? 'HYBRID').toString();
        }

        final nextAddons = <String, bool>{};
        for (final row in entRows) {
          final m = Map<String, dynamic>.from(row as Map);
          final k = (m['addon_key'] ?? '').toString().trim().toLowerCase();
          if (k.isNotEmpty) {
            nextAddons[k] = m['is_enabled'] == true;
          }
        }
        _addons = nextAddons;
        _loadedOrgId = orgId;

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          '$_kCachePrefix$orgId',
          jsonEncode({
            'plan': _plan,
            'mobile_punch_enabled': _mobilePunchEnabled,
            'attendance_mode': _attendanceMode,
            'addons': _addons,
          }),
        );

        notifyListeners();
        secureLog(
          '[Entitlements] Synced for org=$orgId plan=$_plan fleet=$isFleetTrackingEnabled face=$isFaceAttendEnabled lms=$isLmsEnabled',
        );
      } catch (e) {
        secureLog('[Entitlements] Supabase sync notice: $e');
      }
    }();

    _inFlight = future;
    try {
      await future;
    } finally {
      _inFlight = null;
    }
  }

  void reset() {
    _loadedOrgId = null;
    _plan = 'Professional';
    _mobilePunchEnabled = true;
    _attendanceMode = 'HYBRID';
    _addons = {};
    notifyListeners();
  }
}
