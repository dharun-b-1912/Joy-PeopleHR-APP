import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../core/services/attendance_service.dart';
import '../core/services/shift_tracking_service.dart';

/// Bright white-circle, green-stroke live shift tracking overlay.
/// Tap to open Shift Running Timer, KM Meter, In Office vs Traveling mode,
/// GPS recalibration, and Display Over Other Apps permission control.
class LiveShiftTrackingOverlay extends StatefulWidget {
  const LiveShiftTrackingOverlay({super.key});

  @override
  State<LiveShiftTrackingOverlay> createState() => _LiveShiftTrackingOverlayState();
}

class _LiveShiftTrackingOverlayState extends State<LiveShiftTrackingOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  Timer? _clockTimer;
  Offset? _offset;
  bool _isCalibrating = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat(reverse: true);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ShiftTrackingService.instance.isTracking) {
        setState(() {});
      }
    });
    ShiftTrackingService.instance.addListener(_onTrackingChanged);
  }

  void _onTrackingChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    ShiftTrackingService.instance.removeListener(_onTrackingChanged);
    _pulseController.dispose();
    super.dispose();
  }

  String _formatShiftElapsed() {
    final checkIn = AttendanceService.instance.session.checkInTime;
    if (checkIn == null) return '00:00:00';
    final diff = DateTime.now().difference(checkIn);
    if (diff.isNegative) return '00:00:00';
    final hrs = diff.inHours.toString().padLeft(2, '0');
    final mins = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final secs = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return '$hrs:$mins:$secs';
  }

  Future<void> _showTelemetryPopup(BuildContext context) async {
    bool overlayGranted = await Permission.systemAlertWindow.isGranted;
    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final svc = ShiftTrackingService.instance;
          final km = (svc.cumulativeDistanceMeters / 1000.0).toStringAsFixed(2);
          final speed = svc.currentSpeedKmh.toStringAsFixed(1);
          final elapsed = _formatShiftElapsed();
          final isTraveling = svc.isMoving || svc.currentSpeedKmh >= 2.0;

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF16A34A)),
                      ),
                      child: Icon(
                        isTraveling ? Icons.directions_bike_rounded : Icons.business_rounded,
                        color: const Color(0xFF16A34A),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Live Shift & Route Telemetry',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isTraveling ? 'Mode: Traveling / Field Visit' : 'Mode: In Office / Stationary',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: isTraveling ? const Color(0xFF0284C7) : const Color(0xFF16A34A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: isTraveling ? const Color(0xFFE0F2FE) : const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isTraveling ? const Color(0xFF0EA5E9) : const Color(0xFF16A34A),
                        ),
                      ),
                      child: Text(
                        isTraveling ? 'TRAVELING' : 'IN OFFICE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: isTraveling ? const Color(0xFF0369A1) : const Color(0xFF15803D),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _MetricCard(
                        icon: Icons.timer_outlined,
                        label: 'Shift Running',
                        value: elapsed,
                        accent: const Color(0xFF16A34A),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MetricCard(
                        icon: Icons.speed_rounded,
                        label: 'Speed',
                        value: '$speed km/h',
                        accent: const Color(0xFF0EA5E9),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MetricCard(
                        icon: Icons.route_rounded,
                        label: 'KM Meter',
                        value: '$km km',
                        accent: const Color(0xFF16A34A),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        overlayGranted ? Icons.layers_rounded : Icons.layers_outlined,
                        size: 18,
                        color: overlayGranted ? const Color(0xFF16A34A) : const Color(0xFF64748B),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          overlayGranted
                              ? 'Display Over Other Apps: Allowed'
                              : 'Display Over Other Apps: Not Allowed',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (!overlayGranted)
                        TextButton(
                          onPressed: () async {
                            final status = await Permission.systemAlertWindow.request();
                            if (ctx.mounted) {
                              setSheetState(() => overlayGranted = status.isGranted);
                            }
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF16A34A),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          child: const Text('Allow', style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _isCalibrating
                            ? null
                            : () async {
                                setSheetState(() => _isCalibrating = true);
                                await svc.syncCurrentDeviceLocation(
                                  status: isTraveling ? 'moving' : 'on_duty',
                                );
                                if (ctx.mounted) {
                                  setSheetState(() => _isCalibrating = false);
                                }
                              },
                        icon: _isCalibrating
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.my_location_rounded, size: 18),
                        label: Text(_isCalibrating ? 'Calibrating GPS...' : 'Calibrate GPS & KM'),
                      ),
                    ),
                    if (!svc.isAlwaysGranted) ...[
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF16A34A),
                          side: const BorderSide(color: Color(0xFF16A34A), width: 1.5),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await Geolocator.openAppSettings();
                        },
                        icon: const Icon(Icons.location_on_outlined, size: 18),
                        label: const Text('Always Allow'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final svc = ShiftTrackingService.instance;
    if (!svc.isTracking) return const SizedBox.shrink();

    final size = MediaQuery.of(context).size;
    final pos = _offset ?? Offset(size.width - 82, size.height - 178);
    final speedInt = svc.currentSpeedKmh.round();

    return Positioned(
      left: pos.dx.clamp(8.0, size.width - 76),
      top: pos.dy.clamp(48.0, size.height - 150),
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            final cur = _offset ?? pos;
            _offset = Offset(cur.dx + details.delta.dx, cur.dy + details.delta.dy);
          });
        },
        onTap: () => _showTelemetryPopup(context),
        child: AnimatedBuilder(
          animation: _pulseController,
          builder: (context, child) {
            final glow = 2.0 + (_pulseController.value * 4.0);
            return Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF16A34A), width: 3.0),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF16A34A).withValues(alpha: 0.30),
                    blurRadius: glow * 2.5,
                    spreadRadius: glow * 0.35,
                  ),
                ],
              ),
              child: child,
            );
          },
          child: Stack(
            alignment: Alignment.center,
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '$speedInt',
                    style: const TextStyle(
                      color: Color(0xFF15803D),
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(height: 1),
                  const Text(
                    'km/h',
                    style: TextStyle(
                      color: Color(0xFF16A34A),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              if (!svc.isAlwaysGranted)
                Positioned(
                  top: 3,
                  right: 3,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color accent;

  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: accent),
          const SizedBox(height: 5),
          Text(label, style: const TextStyle(fontSize: 10.5, color: Color(0xFF475569), fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
        ],
      ),
    );
  }
}
