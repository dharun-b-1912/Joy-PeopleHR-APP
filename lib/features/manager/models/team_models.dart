import 'package:flutter/material.dart';
import '../../../core/theme/klarna_tokens.dart';

/// Zero-dependency date/time formatting helpers for the Team Management module.
class TeamDateFmt {
  TeamDateFmt._();

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  static String isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String time12h(DateTime? dt) {
    if (dt == null) return '—';
    final h24 = dt.hour;
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '${h12.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} $period';
  }

  static String dayHeader(DateTime d) =>
      '${_weekdays[d.weekday - 1]}, ${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';

  static String shortDateTime(DateTime? dt) {
    if (dt == null) return '';
    return '${dt.day.toString().padLeft(2, '0')} ${_months[dt.month - 1]}, ${time12h(dt)}';
  }
}

enum TeamAttendanceState {
  absent,
  missedOut,
  late,
  working,
  checkedOut,
  onLeave,
  weekOff,
}

extension TeamAttendanceStateX on TeamAttendanceState {
  String get label {
    switch (this) {
      case TeamAttendanceState.absent:
        return 'Absent';
      case TeamAttendanceState.missedOut:
        return 'Missed OUT';
      case TeamAttendanceState.late:
        return 'Late';
      case TeamAttendanceState.working:
        return 'Working';
      case TeamAttendanceState.checkedOut:
        return 'Checked Out';
      case TeamAttendanceState.onLeave:
        return 'On Leave';
      case TeamAttendanceState.weekOff:
        return 'Week Off';
    }
  }

  /// Lower sorts first inside each department (exceptions at top).
  int get sortPriority {
    switch (this) {
      case TeamAttendanceState.absent:
        return 0;
      case TeamAttendanceState.missedOut:
        return 1;
      case TeamAttendanceState.late:
        return 2;
      case TeamAttendanceState.working:
        return 3;
      case TeamAttendanceState.checkedOut:
        return 4;
      case TeamAttendanceState.onLeave:
        return 5;
      case TeamAttendanceState.weekOff:
        return 6;
    }
  }

  Color get bgColor {
    switch (this) {
      case TeamAttendanceState.absent:
      case TeamAttendanceState.missedOut:
        return AppColors.alertBg;
      case TeamAttendanceState.late:
        return AppColors.peachBg;
      case TeamAttendanceState.working:
      case TeamAttendanceState.checkedOut:
        return AppColors.mintBg;
      case TeamAttendanceState.onLeave:
        return AppColors.lavenderBg;
      case TeamAttendanceState.weekOff:
        return AppColors.skyBg;
    }
  }

  Color get fgColor {
    switch (this) {
      case TeamAttendanceState.absent:
      case TeamAttendanceState.missedOut:
        return AppColors.alertFg;
      case TeamAttendanceState.late:
        return AppColors.peachFg;
      case TeamAttendanceState.working:
      case TeamAttendanceState.checkedOut:
        return AppColors.mintFg;
      case TeamAttendanceState.onLeave:
        return AppColors.lavenderFg;
      case TeamAttendanceState.weekOff:
        return AppColors.skyFg;
    }
  }
}

class TeamMemberStatus {
  final String employeeUuid;
  final String employeeCode;
  final String fullName;
  final String designation;
  final String department;
  final String? phone;
  final String? email;
  final String? avatarUrl;
  final String? biometricPin;
  final TeamAttendanceState state;
  final DateTime? checkInTime;
  final DateTime? checkOutTime;
  final String punchSource;
  final int workedMinutes;
  final int overtimeMinutes;
  final int lateMinutes;
  final String? shiftLabel;
  final String? remarks;

  const TeamMemberStatus({
    required this.employeeUuid,
    required this.employeeCode,
    required this.fullName,
    required this.designation,
    required this.department,
    this.phone,
    this.email,
    this.avatarUrl,
    this.biometricPin,
    required this.state,
    this.checkInTime,
    this.checkOutTime,
    this.punchSource = '',
    this.workedMinutes = 0,
    this.overtimeMinutes = 0,
    this.lateMinutes = 0,
    this.shiftLabel,
    this.remarks,
  });

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  String get workedDurationLabel {
    final mins = workedMinutes;
    if (mins <= 0) return '—';
    final h = mins ~/ 60;
    final m = mins % 60;
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  String get overtimeLabel {
    if (overtimeMinutes <= 0) return '';
    final h = overtimeMinutes ~/ 60;
    final m = overtimeMinutes % 60;
    if (h == 0) return '+${m}m OT';
    if (m == 0) return '+${h}h OT';
    return '+${h}h ${m}m OT';
  }

  bool get isPresentOrLate =>
      state == TeamAttendanceState.working ||
      state == TeamAttendanceState.checkedOut ||
      state == TeamAttendanceState.late ||
      state == TeamAttendanceState.missedOut;
}

class TeamSummary {
  final int total;
  final int present;
  final int working;
  final int late;
  final int absent;
  final int missedOut;
  final int onLeave;
  final int weekOff;
  final int pendingApprovals;

  const TeamSummary({
    this.total = 0,
    this.present = 0,
    this.working = 0,
    this.late = 0,
    this.absent = 0,
    this.missedOut = 0,
    this.onLeave = 0,
    this.weekOff = 0,
    this.pendingApprovals = 0,
  });

  factory TeamSummary.fromMembers(List<TeamMemberStatus> members, int pendingApprovals) {
    int present = 0, working = 0, late = 0, absent = 0, missedOut = 0, onLeave = 0, weekOff = 0;
    for (final m in members) {
      switch (m.state) {
        case TeamAttendanceState.working:
          present++;
          working++;
          break;
        case TeamAttendanceState.checkedOut:
          present++;
          break;
        case TeamAttendanceState.late:
          present++;
          late++;
          break;
        case TeamAttendanceState.missedOut:
          present++;
          missedOut++;
          break;
        case TeamAttendanceState.absent:
          absent++;
          break;
        case TeamAttendanceState.onLeave:
          onLeave++;
          break;
        case TeamAttendanceState.weekOff:
          weekOff++;
          break;
      }
    }
    return TeamSummary(
      total: members.length,
      present: present,
      working: working,
      late: late,
      absent: absent,
      missedOut: missedOut,
      onLeave: onLeave,
      weekOff: weekOff,
      pendingApprovals: pendingApprovals,
    );
  }
}

enum ApprovalKind { leave, regularization, overtime, wfh }

extension ApprovalKindX on ApprovalKind {
  String get label {
    switch (this) {
      case ApprovalKind.leave:
        return 'Leave';
      case ApprovalKind.regularization:
        return 'Regularization';
      case ApprovalKind.overtime:
        return 'Overtime';
      case ApprovalKind.wfh:
        return 'WFH';
    }
  }

  String get route {
    switch (this) {
      case ApprovalKind.leave:
        return 'leaves';
      case ApprovalKind.regularization:
      case ApprovalKind.overtime:
      case ApprovalKind.wfh:
        return 'attendance';
    }
  }

  Color get bgColor {
    switch (this) {
      case ApprovalKind.leave:
        return AppColors.lavenderBg;
      case ApprovalKind.regularization:
        return AppColors.skyBg;
      case ApprovalKind.overtime:
        return AppColors.peachBg;
      case ApprovalKind.wfh:
        return AppColors.mintBg;
    }
  }

  Color get fgColor {
    switch (this) {
      case ApprovalKind.leave:
        return AppColors.lavenderFg;
      case ApprovalKind.regularization:
        return AppColors.skyFg;
      case ApprovalKind.overtime:
        return AppColors.peachFg;
      case ApprovalKind.wfh:
        return AppColors.mintFg;
    }
  }
}

class TeamApprovalItem {
  final String id;
  final ApprovalKind kind;
  final String employeeUuid;
  final String employeeCode;
  final String employeeName;
  final String department;
  final String headline;
  final String periodLabel;
  final String reason;
  final String status;
  final DateTime? createdAt;
  final String sourceTable;
  final Map<String, dynamic> raw;

  const TeamApprovalItem({
    required this.id,
    required this.kind,
    required this.employeeUuid,
    required this.employeeCode,
    required this.employeeName,
    required this.department,
    required this.headline,
    required this.periodLabel,
    required this.reason,
    required this.status,
    this.createdAt,
    required this.sourceTable,
    this.raw = const {},
  });

  String get initials {
    final parts = employeeName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}
