import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/controllers/employee_controller.dart';
import '../../../../core/services/shift_duration_calculator.dart';
import '../../../../core/services/user_service.dart';
import '../../../../core/theme/klarna_tokens.dart';
import '../../../../core/utils/secure_log.dart';
import '../../../../models/employee_models.dart';
import '../../../../widgets/core/app_button.dart';
import '../../../../widgets/workforce_request_modal.dart';

void showOnDutyModal(BuildContext context) {
  showWorkForceRequestModal(
    context: context,
    builder: (ctx) => const OnDutyModal(),
  );
}

/// Production On-Duty (OD) Request Form backed directly by `attendance_regularizations`
/// with strict authenticated tenant & employee isolation (zero mock/fallback data).
class OnDutyModal extends StatefulWidget {
  const OnDutyModal({super.key});

  @override
  State<OnDutyModal> createState() => _OnDutyModalState();
}

class _OnDutyModalState extends State<OnDutyModal> {
  DateTime _selectedDate = DateTime.now();

  String _allocatedShiftName = '';
  String _allocatedShiftWindow = '';
  bool _isOffDay = false;

  TimeOfDay _inTime = const TimeOfDay(hour: 9, minute: 30);
  TimeOfDay _outTime = const TimeOfDay(hour: 18, minute: 30);
  final TextEditingController _locationController = TextEditingController();
  final TextEditingController _reasonController = TextEditingController();
  String? _errorText;
  bool _isSubmitting = false;

  final List<String> _quickPurposes = const [
    'Client Visit',
    'Field Service',
    'Vendor Inspection',
    'Bank / Govt Work',
    'Site Installation',
  ];

  @override
  void initState() {
    super.initState();
    _resolveShiftForDate(_selectedDate);
  }

  @override
  void dispose() {
    _locationController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  void _resolveShiftForDate(DateTime date) {
    final rosters = MoreModulesController.instance.rosters;
    ShiftRosterModel? matchingRoster;
    try {
      matchingRoster = rosters.firstWhere(
        (r) => r.date.day == date.day && r.date.month == date.month && r.date.year == date.year,
      );
    } catch (_) {
      matchingRoster = null;
    }

    if (matchingRoster != null) {
      if (matchingRoster.isOffDay) {
        _isOffDay = true;
        _allocatedShiftName = 'Week Off';
        _allocatedShiftWindow = 'Weekly Off Day';
      } else {
        _isOffDay = false;
        _allocatedShiftName = matchingRoster.shiftName;
        _allocatedShiftWindow = '${matchingRoster.startTime} — ${matchingRoster.endTime}';
        _parseShiftTimes(matchingRoster.startTime, matchingRoster.endTime);
      }
    } else {
      final user = UserService.instance.currentUser;
      _isOffDay = date.weekday == DateTime.sunday;
      _allocatedShiftName = user.shiftName?.isNotEmpty == true ? user.shiftName! : 'Assigned Shift';
      _allocatedShiftWindow = '${user.shiftStart} — ${user.shiftEnd}';
      _parseShiftTimes(user.shiftStart, user.shiftEnd);
    }

    _syncShiftFromSupabase(date);
  }

  Future<void> _syncShiftFromSupabase(DateTime date) async {
    try {
      final user = UserService.instance.currentUser;
      final empId = user.resolvedEmployeeId;
      final orgId = user.tenantId.isNotEmpty ? user.tenantId : user.companyId;
      if (empId.isEmpty || orgId.isEmpty) return;

      final dateStr =
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

      final rosterRes = await Supabase.instance.client
          .from('shift_rosters')
          .select('shift_name, start_time, end_time, is_off_day')
          .eq('organization_id', orgId)
          .eq('employee_id', empId)
          .eq('roster_date', dateStr)
          .maybeSingle();

      if (rosterRes != null && mounted) {
        final isOff = rosterRes['is_off_day'] == true;
        if (isOff) {
          setState(() {
            _isOffDay = true;
            _allocatedShiftName = 'Week Off';
            _allocatedShiftWindow = 'Weekly Off Day';
          });
        } else {
          final rawStart = rosterRes['start_time']?.toString() ?? '';
          final rawEnd = rosterRes['end_time']?.toString() ?? '';
          final sName = rosterRes['shift_name']?.toString() ?? _allocatedShiftName;
          if (rawStart.isNotEmpty && rawEnd.isNotEmpty) {
            final calc = ShiftDurationCalculator.instance.calculate(
              startTime: rawStart,
              endTime: rawEnd,
              isOffDay: false,
            );
            setState(() {
              _isOffDay = false;
              _allocatedShiftName = sName;
              _allocatedShiftWindow = '${calc.startTimeAMPM} — ${calc.endTimeAMPM}';
              _parseShiftTimes(calc.startTimeAMPM, calc.endTimeAMPM);
            });
          }
        }
      }
    } catch (e) {
      secureLog('[OnDutyModal] Shift resolution notice: $e');
    }
  }

  void _parseShiftTimes(String startStr, String endStr) {
    final parsedIn = _parseTimeOfDay(startStr);
    final parsedOut = _parseTimeOfDay(endStr);
    if (parsedIn != null) _inTime = parsedIn;
    if (parsedOut != null) _outTime = parsedOut;
  }

  TimeOfDay? _parseTimeOfDay(String timeStr) {
    try {
      final parts = timeStr.trim().split(' ');
      final times = parts[0].split(':');
      int hour = int.parse(times[0]);
      final minute = int.parse(times[1]);
      if (parts.length > 1) {
        final ampm = parts[1].toUpperCase();
        if (ampm == 'PM' && hour < 12) hour += 12;
        if (ampm == 'AM' && hour == 12) hour = 0;
      }
      return TimeOfDay(hour: hour, minute: minute);
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now().subtract(const Duration(days: 90)),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primary,
              onPrimary: Colors.white,
              onSurface: AppColors.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _resolveShiftForDate(picked);
      });
    }
  }

  Future<void> _pickInTime() async {
    final picked = await showTimePicker(context: context, initialTime: _inTime);
    if (picked != null) setState(() => _inTime = picked);
  }

  Future<void> _pickOutTime() async {
    final picked = await showTimePicker(context: context, initialTime: _outTime);
    if (picked != null) setState(() => _outTime = picked);
  }

  String _formatTimeDisplay(TimeOfDay tod) {
    final hour = tod.hour == 0 ? 12 : (tod.hour > 12 ? tod.hour - 12 : tod.hour);
    final period = tod.hour >= 12 ? 'PM' : 'AM';
    final min = tod.minute.toString().padLeft(2, '0');
    return '${hour.toString().padLeft(2, '0')}:$min $period';
  }

  String _formatTime24(TimeOfDay tod) =>
      '${tod.hour.toString().padLeft(2, '0')}:${tod.minute.toString().padLeft(2, '0')}:00';

  String _computeDurationLabel() {
    final inMins = _inTime.hour * 60 + _inTime.minute;
    final outMins = _outTime.hour * 60 + _outTime.minute;
    final diff = outMins - inMins;
    if (diff <= 0) return 'Invalid time range';
    final h = diff ~/ 60;
    final m = diff % 60;
    return '${h}h ${m}m On-Duty';
  }

  Future<void> _submitOnDuty() async {
    final location = _locationController.text.trim();
    final reason = _reasonController.text.trim();

    if (location.isEmpty) {
      setState(() => _errorText = 'Please enter client or site location.');
      return;
    }
    if (reason.isEmpty) {
      setState(() => _errorText = 'Please enter the On-Duty purpose / reason.');
      return;
    }

    final inMins = _inTime.hour * 60 + _inTime.minute;
    final outMins = _outTime.hour * 60 + _outTime.minute;
    if (outMins <= inMins) {
      setState(() => _errorText = 'Out Time must be after In Time.');
      return;
    }

    final user = UserService.instance.currentUser;
    if (user.resolvedEmployeeId.isEmpty ||
        (user.tenantId.isEmpty && user.companyId.isEmpty)) {
      setState(() => _errorText = 'Authenticated employee profile not loaded. Please refresh.');
      return;
    }

    final existingPending = AttendanceDetailController.instance.regularizations.any((r) =>
        r.date.year == _selectedDate.year &&
        r.date.month == _selectedDate.month &&
        r.date.day == _selectedDate.day &&
        r.statusState != RegularizationStatusState.rejected);
    if (existingPending) {
      setState(() => _errorText = 'An attendance / On-Duty request already exists for this date.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final success = await AttendanceDetailController.instance.submitRegularization(
        date: _selectedDate,
        inTime: _formatTime24(_inTime),
        outTime: _formatTime24(_outTime),
        reason: '[ON_DUTY] $location — $reason',
        shiftName: _allocatedShiftName,
        shiftWindow: _allocatedShiftWindow,
      );

      if (mounted) {
        setState(() => _isSubmitting = false);
        nav.pop();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              success
                  ? 'On-Duty request submitted for HR approval'
                  : 'Unable to submit On-Duty request. Please try again.',
            ),
            backgroundColor: success ? AppColors.primary : AppColors.statusError,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorText = 'Submission error: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const months = [
      '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final dateLabel = '${_selectedDate.day} ${months[_selectedDate.month]} ${_selectedDate.year}';

    return Material(
      type: MaterialType.transparency,
      child: DefaultTextStyle(
        style: const TextStyle(
          decoration: TextDecoration.none,
          color: AppColors.textPrimary,
        ),
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.90),
        child: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Request On-Duty (OD)', style: AppTypography.titleLarge),
                    IconButton(
                      icon: const Icon(CupertinoIcons.xmark_circle_fill, color: AppColors.textMuted),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                Text(
                  'Submit field visit / client site In & Out timings for HR approval',
                  style: AppTypography.caption,
                ),
                AppSpacing.gapMD,
                Text('On-Duty Date', style: AppTypography.caption.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                InkWell(
                  onTap: _pickDate,
                  borderRadius: AppRadius.borderMd,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: AppColors.slateBg,
                      borderRadius: AppRadius.borderMd,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(CupertinoIcons.calendar, size: 18, color: AppColors.primary),
                            const SizedBox(width: 10),
                            Text(dateLabel, style: AppTypography.bodyLarge.copyWith(fontWeight: FontWeight.w600)),
                          ],
                        ),
                        const Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.textMuted),
                      ],
                    ),
                  ),
                ),
                AppSpacing.gapMD,
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: _isOffDay ? AppColors.slateBg : AppColors.mintBg,
                    borderRadius: AppRadius.borderMd,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '$_allocatedShiftName ($_allocatedShiftWindow)',
                          style: AppTypography.caption.copyWith(
                            fontWeight: FontWeight.w700,
                            color: _isOffDay ? AppColors.slateFg : AppColors.mintFg,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _computeDurationLabel(),
                        style: AppTypography.caption.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                AppSpacing.gapMD,
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('In Time', style: AppTypography.caption.copyWith(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          InkWell(
                            onTap: _pickInTime,
                            borderRadius: AppRadius.borderMd,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                              decoration: BoxDecoration(
                                color: AppColors.slateBg,
                                borderRadius: AppRadius.borderMd,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(_formatTimeDisplay(_inTime), style: AppTypography.bodyLarge.copyWith(fontWeight: FontWeight.w600)),
                                  const Icon(CupertinoIcons.clock, size: 16, color: AppColors.textMuted),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Out Time', style: AppTypography.caption.copyWith(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          InkWell(
                            onTap: _pickOutTime,
                            borderRadius: AppRadius.borderMd,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                              decoration: BoxDecoration(
                                color: AppColors.slateBg,
                                borderRadius: AppRadius.borderMd,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(_formatTimeDisplay(_outTime), style: AppTypography.bodyLarge.copyWith(fontWeight: FontWeight.w600)),
                                  const Icon(CupertinoIcons.clock, size: 16, color: AppColors.textMuted),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                AppSpacing.gapMD,
                Text('Client / Site Location', style: AppTypography.caption.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                TextField(
                  controller: _locationController,
                  decoration: InputDecoration(
                    hintText: 'e.g. Watertec Unit 1 / Client Office, Coimbatore',
                    hintStyle: AppTypography.caption.copyWith(color: AppColors.textMuted),
                    filled: true,
                    fillColor: AppColors.slateBg,
                    border: OutlineInputBorder(
                      borderRadius: AppRadius.borderMd,
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                AppSpacing.gapMD,
                Text('On-Duty Purpose / Reason', style: AppTypography.caption.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _quickPurposes.map((q) {
                    final selected = _reasonController.text == q;
                    return GestureDetector(
                      onTap: () => setState(() => _reasonController.text = q),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: selected ? AppColors.mintBg : AppColors.slateBg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: selected ? AppColors.primary : Colors.transparent,
                          ),
                        ),
                        child: Text(
                          q,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: selected ? AppColors.primary : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _reasonController,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: 'Describe the On-Duty work / visit purpose...',
                    hintStyle: AppTypography.caption.copyWith(color: AppColors.textMuted),
                    filled: true,
                    fillColor: AppColors.slateBg,
                    border: OutlineInputBorder(
                      borderRadius: AppRadius.borderMd,
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.all(14),
                  ),
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _errorText!,
                    style: AppTypography.caption.copyWith(
                      color: AppColors.statusError,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                AppSpacing.gapLG,
                AppButton(
                  label: _isSubmitting ? 'Submitting...' : 'Submit On-Duty Request',
                  onPressed: _isSubmitting ? null : _submitOnDuty,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    ),
    );
  }
}
