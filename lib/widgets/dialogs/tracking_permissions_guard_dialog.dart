import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/services/device_health_reporter.dart';
import '../../core/services/push_notification_service.dart';
import '../../core/services/user_service.dart';
import '../../core/theme/klarna_tokens.dart';

class _TrackingPermState {
  final bool gpsOn;
  final bool locationAlways;
  final bool batteryUnrestricted;
  final bool notificationsOn;

  const _TrackingPermState({
    required this.gpsOn,
    required this.locationAlways,
    required this.batteryUnrestricted,
    required this.notificationsOn,
  });

  bool get allReady => gpsOn && locationAlways && batteryUnrestricted && notificationsOn;
  int get missingCount =>
      (gpsOn ? 0 : 1) +
      (locationAlways ? 0 : 1) +
      (batteryUnrestricted ? 0 : 1) +
      (notificationsOn ? 0 : 1);
}

/// Continuously checks and guides employees to enable all required permissions
/// for reliable background shift tracking (GPS ON, Allow all the time,
/// Unrestricted battery, and Notifications).
class TrackingPermissionsGuardDialog extends StatefulWidget {
  const TrackingPermissionsGuardDialog({super.key});

  static bool _isShowing = false;
  static DateTime? _lastDismissedAt;

  /// Checks all 4 background-tracking requirements on mobile and displays
  /// the guided checklist popup whenever any requirement is missing.
  static Future<void> checkAndShowIfNeeded(
    BuildContext context, {
    bool ignoreCooldown = false,
  }) async {
    if (kIsWeb || _isShowing || !context.mounted) return;
    if (!ignoreCooldown &&
        _lastDismissedAt != null &&
        DateTime.now().difference(_lastDismissedAt!).inSeconds < 90) {
      return;
    }

    final state = await _readState();
    _reportHealth(state);

    if (state.allReady || !context.mounted) return;

    _isShowing = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (_) => const TrackingPermissionsGuardDialog(),
      );
    } finally {
      _isShowing = false;
      _lastDismissedAt = DateTime.now();
    }
  }

  static Future<_TrackingPermState> _readState() async {
    bool gpsOn = false;
    bool locationAlways = false;
    bool batteryUnrestricted = false;
    bool notificationsOn = false;

    try {
      gpsOn = await Geolocator.isLocationServiceEnabled();
    } catch (_) {}

    try {
      final perm = await Geolocator.checkPermission();
      locationAlways = perm == LocationPermission.always;
    } catch (_) {}

    try {
      batteryUnrestricted = await Permission.ignoreBatteryOptimizations.isGranted;
    } catch (_) {}

    try {
      notificationsOn = await Permission.notification.isGranted;
    } catch (_) {}

    return _TrackingPermState(
      gpsOn: gpsOn,
      locationAlways: locationAlways,
      batteryUnrestricted: batteryUnrestricted,
      notificationsOn: notificationsOn,
    );
  }

  static void _reportHealth(_TrackingPermState s) {
    final user = UserService.instance.currentUser;
    final orgId = user.organizationId ?? user.companyId;
    final empId = user.employeeUuid ?? user.dataId;
    if (orgId.isNotEmpty && empId.isNotEmpty) {
      DeviceHealthReporter.report(
        organizationId: orgId,
        employeeId: empId,
        gpsEnabledOverride: s.gpsOn,
      );
    }
  }

  @override
  State<TrackingPermissionsGuardDialog> createState() => _TrackingPermissionsGuardDialogState();
}

class _TrackingPermissionsGuardDialogState extends State<TrackingPermissionsGuardDialog>
    with WidgetsBindingObserver {
  _TrackingPermState? _state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final s = await TrackingPermissionsGuardDialog._readState();
    TrackingPermissionsGuardDialog._reportHealth(s);
    if (!mounted) return;
    setState(() => _state = s);
    if (s.allReady) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    return AlertDialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.peachBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(CupertinoIcons.shield_lefthalf_fill, color: AppColors.peachFg, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Action Needed for Tracking',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                Text(
                  s == null
                      ? 'Checking device settings...'
                      : '${s.missingCount} setting(s) need attention',
                  style: AppTypography.caption.copyWith(color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
      content: s == null
          ? const SizedBox(
              height: 100,
              child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
            )
          : SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Please turn on these settings so shift attendance and live GPS continue working even when the app is minimized or the screen is locked:',
                    style: AppTypography.bodySmall.copyWith(color: AppColors.textPrimary, height: 1.35),
                  ),
                  const SizedBox(height: 12),
                  _PermRow(
                    icon: CupertinoIcons.location_solid,
                    title: 'Phone GPS / Location',
                    instruction: 'Turn ON device Location toggle in quick settings.',
                    ok: s.gpsOn,
                    buttonLabel: 'Turn On',
                    onFix: () async {
                      await Geolocator.openLocationSettings();
                    },
                  ),
                  const SizedBox(height: 8),
                  _PermRow(
                    icon: CupertinoIcons.compass_fill,
                    title: 'Location: Allow All the Time',
                    instruction: 'Open App Permissions → Location → select "Allow all the time".',
                    ok: s.locationAlways,
                    buttonLabel: 'Allow',
                    onFix: () async {
                      final perm = await Geolocator.checkPermission();
                      if (perm == LocationPermission.denied) {
                        await Geolocator.requestPermission();
                      }
                      final after = await Geolocator.checkPermission();
                      if (after != LocationPermission.always) {
                        await openAppSettings();
                      }
                      await _refresh();
                    },
                  ),
                  const SizedBox(height: 8),
                  _PermRow(
                    icon: CupertinoIcons.battery_100,
                    title: 'Battery: Unrestricted',
                    instruction: 'Set Battery usage to "Unrestricted" / "No restrictions" (important on Oppo, OnePlus, Vivo, Realme, Xiaomi).',
                    ok: s.batteryUnrestricted,
                    buttonLabel: 'Fix',
                    onFix: () async {
                      final ok = await PushNotificationService.instance.requestBatteryOptimizationExemption();
                      if (!ok) await openAppSettings();
                      await _refresh();
                    },
                  ),
                  const SizedBox(height: 8),
                  _PermRow(
                    icon: CupertinoIcons.bell_fill,
                    title: 'Notifications Allowed',
                    instruction: 'Allow notifications for shift tracking & attendance alerts.',
                    ok: s.notificationsOn,
                    buttonLabel: 'Allow',
                    onFix: () async {
                      final ok = await PushNotificationService.instance.requestNotificationPermission();
                      if (!ok) await PushNotificationService.instance.openNotificationSettings();
                      await _refresh();
                    },
                  ),
                ],
              ),
            ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'Remind Me Later',
            style: TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w600),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _refresh,
          child: const Text('Re-Check', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

class _PermRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String instruction;
  final bool ok;
  final String buttonLabel;
  final VoidCallback onFix;

  const _PermRow({
    required this.icon,
    required this.title,
    required this.instruction,
    required this.ok,
    required this.buttonLabel,
    required this.onFix,
  });

  @override
  Widget build(BuildContext context) {
    final bg = ok ? AppColors.mintBg : AppColors.alertBg;
    final fg = ok ? AppColors.mintFg : AppColors.alertFg;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: fg.withValues(alpha: 0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok ? CupertinoIcons.checkmark_circle_fill : icon,
            color: fg,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ok ? AppColors.mintFg : AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  ok ? 'Enabled properly' : instruction,
                  style: AppTypography.caption.copyWith(
                    color: AppColors.textMuted,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          if (!ok) ...[
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: fg,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 30),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: onFix,
              child: Text(
                buttonLabel,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
