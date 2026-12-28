import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/services/attendance_time_service.dart';
import '../../core/theme/klarna_tokens.dart';

/// Prompts traveling/field employees when their phone timezone differs from their
/// organization's home timezone (e.g. UAE Asia/Dubai vs India Asia/Kolkata).
class RegionMismatchDialog extends StatelessWidget {
  final String assignedTimezone;
  final String deviceTimezone;

  const RegionMismatchDialog({
    super.key,
    required this.assignedTimezone,
    required this.deviceTimezone,
  });

  /// Shows the dialog and returns the chosen IANA timezone (or null if dismissed).
  static Future<String?> show(
    BuildContext context, {
    String assignedTimezone = AttendanceTimeService.defaultTimezone,
  }) {
    final deviceTz = AttendanceTimeService.detectDeviceTimezone();
    return showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (_) => RegionMismatchDialog(
        assignedTimezone: assignedTimezone,
        deviceTimezone: deviceTz,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final deviceLabel = AttendanceTimeService.friendlyRegionLabel(deviceTimezone);
    final homeLabel = AttendanceTimeService.friendlyRegionLabel(assignedTimezone);

    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.skyBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(CupertinoIcons.globe, color: AppColors.skyFg, size: 20),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Region Mismatch Detected',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your device clock is in $deviceLabel, while your assigned region is $homeLabel.',
            style: AppTypography.bodySmall.copyWith(color: AppColors.textPrimary, height: 1.4),
          ),
          const SizedBox(height: 10),
          Text(
            'Which region should apply to your shift timing and attendance today?',
            style: AppTypography.bodySmall.copyWith(color: AppColors.textMuted),
          ),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onPressed: () async {
                await AttendanceTimeService.setTravelTimezoneOverride(deviceTimezone);
                if (context.mounted) Navigator.pop(context, deviceTimezone);
              },
              child: Text(
                'Use $deviceLabel (Travel)',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onPressed: () async {
                await AttendanceTimeService.clearTravelTimezoneOverride();
                if (context.mounted) Navigator.pop(context, assignedTimezone);
              },
              child: Text(
                'Keep Home Region ($homeLabel)',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
