import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_config.dart';
import '../../../core/services/push_sender_service.dart';
import '../../../core/services/session_refresh_guard.dart';
import '../../../core/services/user_service.dart';
import '../../../core/utils/secure_log.dart';
import '../../../core/utils/validators.dart';
import '../models/team_models.dart';

/// Repository powering Reporting Managers, Supervisors, and Team Leads on mobile.
/// Strictly scoped to the authenticated user's organization_id and assigned team.
class TeamManagementRepo extends ChangeNotifier {
  TeamManagementRepo._();
  static final TeamManagementRepo instance = TeamManagementRepo._();

  SupabaseClient get _client => Supabase.instance.client;

  bool isLoading = false;
  bool isApprovalsLoading = false;
  bool hasCheckedAccess = false;
  bool hasTeamAccess = false;
  bool isHrOrAdmin = false;
  bool scopeAllDepartments = false;
  String? lastError;

  String? _myEmployeeUuid;
  String? _myOrgId;
  List<TeamMemberStatus> members = [];
  List<TeamApprovalItem> approvals = [];
  DateTime selectedDate = DateTime.now();
  RealtimeChannel? _realtimeChannel;
  Timer? _realtimeDebounce;
  int _teamLoadSeq = 0;
  DateTime? _lastTeamSyncAt;
  DateTime? _lastApprovalsSyncAt;

  TeamSummary get summary => TeamSummary.fromMembers(members, approvals.length);

  /// Distinct departments ordered alphabetically for filter chips / section headers.
  List<String> get departments {
    final set = <String>{};
    for (final m in members) {
      if (m.department.trim().isNotEmpty) set.add(m.department.trim());
    }
    final list = set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  /// Members sorted by Department (A-Z) -> Status Priority -> Employee Code.
  List<TeamMemberStatus> get orderedMembers {
    final copy = List<TeamMemberStatus>.from(members);
    copy.sort((a, b) {
      final deptCmp = a.department.toLowerCase().compareTo(b.department.toLowerCase());
      if (deptCmp != 0) return deptCmp;
      final stateCmp = a.state.sortPriority.compareTo(b.state.sortPriority);
      if (stateCmp != 0) return stateCmp;
      return a.employeeCode.toLowerCase().compareTo(b.employeeCode.toLowerCase());
    });
    return copy;
  }

  Future<void> _ensureSession() async {
    try {
      final session = _client.auth.currentSession;
      if (session == null) {
        final raw = await SessionRefreshGuard.readStoredSessionRaw();
        if (raw != null && raw.trim().isNotEmpty) {
          await _client.auth.recoverSession(raw);
        }
      } else if (session.isExpired) {
        await SessionRefreshGuard.refreshSafely(_client);
      }
    } catch (e) {
      secureLog('[TeamRepo] _ensureSession notice: $e');
    }
  }

  bool _isElevatedRole(String rawRole) {
    final role = rawRole.toUpperCase();
    return role.contains('ADMIN') ||
        role.contains('HR') ||
        role.contains('FOUNDER') ||
        role.contains('CEO') ||
        role.contains('DIRECTOR') ||
        role.contains('OWNER');
  }

  bool _isManagerRole(String rawRole) {
    final role = rawRole.toUpperCase();
    return _isElevatedRole(role) ||
        role.contains('MANAGER') ||
        role.contains('SUPERVISOR') ||
        role.contains('LEAD') ||
        role == 'TL';
  }

  Future<bool> _resolveIdentity() async {
    final user = UserService.instance.currentUser;
    if (!UserService.instance.isLoggedIn || user.name == 'Guest') return false;

    _myOrgId = (user.organizationId?.isNotEmpty == true)
        ? user.organizationId
        : (user.companyId.isNotEmpty ? user.companyId : null);

    final candidateEmp = user.employeeUuid?.isNotEmpty == true
        ? user.employeeUuid!
        : user.dataId;
    if (Validators.isValidUuid(candidateEmp)) {
      _myEmployeeUuid = candidateEmp;
    }

    if ((_myEmployeeUuid == null || _myOrgId == null) && SupabaseConfig.isConfigured) {
      final authUid = _client.auth.currentUser?.id;
      if (authUid != null && authUid.isNotEmpty) {
        try {
          final prof = await _client
              .from('user_profiles')
              .select('id, organization_id')
              .or('auth_user_id.eq.$authUid,id.eq.$authUid')
              .maybeSingle();
          final profId = prof?['id']?.toString() ?? authUid;
          _myOrgId ??= prof?['organization_id']?.toString();

          final emp = await _client
              .from('employees')
              .select('id, organization_id')
              .or('user_id.eq.$profId,user_id.eq.$authUid')
              .maybeSingle();
          if (emp != null) {
            _myEmployeeUuid ??= emp['id']?.toString();
            _myOrgId ??= emp['organization_id']?.toString();
          }
        } catch (e) {
          secureLog('[TeamRepo] _resolveIdentity notice: $e');
        }
      }
    }

    isHrOrAdmin = _isElevatedRole(user.role);
    return _myOrgId != null && _myOrgId!.isNotEmpty;
  }

  /// Checks whether the logged-in user should see Team Management features.
  /// Unlocks if user has >= 1 assigned employee OR has a manager/TL/supervisor/HR/admin role.
  Future<bool> checkAccess({bool forceRefresh = false}) async {
    if (!SupabaseConfig.isConfigured) {
      hasTeamAccess = false;
      hasCheckedAccess = true;
      notifyListeners();
      return false;
    }
    if (hasCheckedAccess && !forceRefresh) return hasTeamAccess;

    try {
      await _ensureSession();
      final ok = await _resolveIdentity();
      if (!ok) {
        hasTeamAccess = false;
        hasCheckedAccess = true;
        notifyListeners();
        return false;
      }

      final roleEligible = _isManagerRole(UserService.instance.currentUser.role);
      bool hasDirectReports = false;

      if (_myEmployeeUuid != null && Validators.isValidUuid(_myEmployeeUuid!)) {
        try {
          final res = await _client
              .from('employees')
              .select('id')
              .eq('organization_id', _myOrgId!)
              .eq('reporting_manager_id', _myEmployeeUuid!)
              .neq('employment_status', 'TERMINATED')
              .neq('employment_status', 'RESIGNED')
              .limit(1);
          hasDirectReports = res.isNotEmpty;
        } catch (e) {
          secureLog('[TeamRepo] direct report probe notice: $e');
        }
      }

      hasTeamAccess = roleEligible || hasDirectReports;
      hasCheckedAccess = true;

      if (hasTeamAccess) {
        await Future.wait([
          loadTeamForDate(selectedDate),
          loadApprovals(),
        ]);
        _ensureRealtimeSubscribed();
      } else {
        notifyListeners();
      }
      return hasTeamAccess;
    } catch (e) {
      lastError = e.toString();
      hasCheckedAccess = true;
      notifyListeners();
      return false;
    }
  }

  Future<void> toggleScopeAllDepartments(bool value) async {
    if (!isHrOrAdmin) return;
    if (scopeAllDepartments == value) return;
    scopeAllDepartments = value;
    await Future.wait([
      loadTeamForDate(selectedDate),
      loadApprovals(),
    ]);
  }

  /// Fetches assigned team members (or all active org employees for HR/Admin toggle)
  /// along with department, designation, and attendance for [date].
  Future<void> loadTeamForDate(DateTime date, {bool forceRefresh = false}) async {
    if (!SupabaseConfig.isConfigured) return;
    final normalized = DateTime(date.year, date.month, date.day);
    final isSameDate = normalized == selectedDate;
    if (!forceRefresh &&
        isSameDate &&
        members.isNotEmpty &&
        _lastTeamSyncAt != null &&
        DateTime.now().difference(_lastTeamSyncAt!).inSeconds < 15) {
      return;
    }
    final seq = ++_teamLoadSeq;
    selectedDate = normalized;
    isLoading = members.isEmpty;
    lastError = null;
    if (isLoading) notifyListeners();

    try {
      await _ensureSession();
      final ok = await _resolveIdentity();
      if (!ok) {
        members = [];
        return;
      }

      final orgId = _myOrgId!;
      final dateStr = TeamDateFmt.isoDate(selectedDate);

      // 1. Load employees scoped by org + manager/all toggle
      var empQuery = _client
          .from('employees')
          .select(
            'id, employee_code, first_name, last_name, phone, work_email, '
            'avatar_url, employment_status, department_id, designation_id, '
            'reporting_manager_id',
          )
          .eq('organization_id', orgId);

      if (!(isHrOrAdmin && scopeAllDepartments)) {
        if (_myEmployeeUuid != null && Validators.isValidUuid(_myEmployeeUuid!)) {
          empQuery = empQuery.eq('reporting_manager_id', _myEmployeeUuid!);
        } else {
          members = [];
          return;
        }
      }

      final rawEmps = await empQuery.order('employee_code', ascending: true);
      final activeEmps = rawEmps.where((e) {
        final st = (e['employment_status'] ?? 'ACTIVE').toString().toUpperCase();
        return st != 'TERMINATED' && st != 'RESIGNED' && st != 'INACTIVE' && st != 'EXITED';
      }).toList();

      if (activeEmps.isEmpty) {
        members = [];
        return;
      }

      final empIds = activeEmps.map((e) => e['id'].toString()).toList();

      // 2. Fetch departments, designations, attendance_daily, and approved leaves in parallel
      final results = await Future.wait<List<Map<String, dynamic>>>([
        _safeFetch(() => _client
            .from('departments')
            .select('id, name')
            .eq('organization_id', orgId)),
        _safeFetch(() => _client
            .from('designations')
            .select('id, title')
            .eq('organization_id', orgId)),
        _safeFetch(() => _client
            .from('attendance_daily')
            .select('*')
            .eq('organization_id', orgId)
            .eq('attendance_date', dateStr)
            .inFilter('employee_id', empIds)),
        _safeFetch(() => _client
            .from('leave_requests')
            .select('employee_id, status, start_date, end_date, leave_types(name, code)')
            .eq('organization_id', orgId)
            .eq('status', 'APPROVED')
            .lte('start_date', dateStr)
            .gte('end_date', dateStr)
            .inFilter('employee_id', empIds)),
      ]);

      final deptMap = <String, String>{
        for (final d in results[0]) d['id'].toString(): (d['name'] ?? 'General').toString(),
      };
      final desigMap = <String, String>{
        for (final d in results[1]) d['id'].toString(): (d['title'] ?? d['name'] ?? 'Staff').toString(),
      };
      final attMap = <String, Map<String, dynamic>>{
        for (final a in results[2]) a['employee_id'].toString(): a,
      };
      final leaveSet = <String>{
        for (final l in results[3]) l['employee_id'].toString(),
      };

      final isPastDay = selectedDate.isBefore(DateTime(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day,
      ));

      final built = <TeamMemberStatus>[];
      for (final e in activeEmps) {
        final id = e['id'].toString();
        final first = (e['first_name'] ?? '').toString().trim();
        final last = (e['last_name'] ?? '').toString().trim();
        final fullName = '$first $last'.trim().isEmpty
            ? (e['employee_code'] ?? 'Employee').toString()
            : '$first $last'.trim();
        final deptName = deptMap[e['department_id']?.toString()] ?? 'Unassigned';
        final desigName = desigMap[e['designation_id']?.toString()] ?? 'Employee';
        final att = attMap[id];
        final isOnLeave = leaveSet.contains(id);

        final parsedIn = _parseDateTime(att?['check_in_at'] ?? att?['first_in_at'] ?? att?['check_in_time']);
        final parsedOut = _parseDateTime(att?['check_out_at'] ?? att?['last_out_at'] ?? att?['check_out_time']);
        final rawStatus = (att?['status'] ?? att?['attendance_status'] ?? '').toString().toUpperCase();
        final lateMins = _toInt(att?['late_minutes'] ?? att?['late_mins']);
        final otMins = _toInt(att?['overtime_minutes'] ?? att?['ot_mins'] ?? att?['ot_minutes']);
        var workMins = _toInt(att?['work_minutes'] ?? att?['work_mins'] ?? att?['net_work_minutes']);
        if (workMins == 0 && parsedIn != null) {
          final endRef = parsedOut ?? (isPastDay ? parsedIn : DateTime.now());
          final diff = endRef.difference(parsedIn).inMinutes;
          if (diff > 0) workMins = diff;
        }

        final state = _deriveState(
          rawStatus: rawStatus,
          checkIn: parsedIn,
          checkOut: parsedOut,
          lateMins: lateMins,
          isOnLeave: isOnLeave,
          isPastDay: isPastDay,
        );

        final sourceRaw = (att?['punch_source'] ?? att?['source'] ?? att?['check_in_source'] ?? '').toString();

        built.add(
          TeamMemberStatus(
            employeeUuid: id,
            employeeCode: (e['employee_code'] ?? '').toString(),
            fullName: fullName,
            designation: desigName,
            department: deptName,
            phone: e['phone']?.toString(),
            email: e['work_email']?.toString(),
            avatarUrl: e['avatar_url']?.toString(),
            biometricPin: null,
            state: state,
            checkInTime: parsedIn,
            checkOutTime: parsedOut,
            punchSource: _friendlySource(sourceRaw),
            workedMinutes: workMins,
            overtimeMinutes: otMins,
            lateMinutes: lateMins,
            shiftLabel: att?['shift_code']?.toString() ?? att?['shift_name']?.toString(),
            remarks: att?['remarks']?.toString(),
          ),
        );
      }

      if (seq != _teamLoadSeq) return; // Discard stale response from rapid date switching
      members = built;
      _lastTeamSyncAt = DateTime.now();
    } catch (e) {
      if (seq != _teamLoadSeq) return;
      lastError = e.toString();
      secureLog('[TeamRepo] loadTeamForDate error: $e');
    } finally {
      if (seq == _teamLoadSeq) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Loads unified pending approvals across Leave, Regularization, OT, and WFH.
  Future<void> loadApprovals({bool forceRefresh = false}) async {
    if (!SupabaseConfig.isConfigured) return;
    if (!forceRefresh &&
        _lastApprovalsSyncAt != null &&
        DateTime.now().difference(_lastApprovalsSyncAt!).inSeconds < 15) {
      return;
    }
    isApprovalsLoading = approvals.isEmpty;
    if (isApprovalsLoading) notifyListeners();

    try {
      await _ensureSession();
      final ok = await _resolveIdentity();
      if (!ok) {
        approvals = [];
        return;
      }

      final orgId = _myOrgId!;
      final empMap = <String, TeamMemberStatus>{
        for (final m in members) m.employeeUuid: m,
      };

      // If members hasn't loaded yet, fetch minimal employee IDs for scoping
      List<String> scopedIds = empMap.keys.toList();
      if (!(isHrOrAdmin && scopeAllDepartments) && scopedIds.isEmpty) {
        if (_myEmployeeUuid != null && Validators.isValidUuid(_myEmployeeUuid!)) {
          final rows = await _safeFetch(() => _client
              .from('employees')
              .select('id, employee_code, first_name, last_name')
              .eq('organization_id', orgId)
              .eq('reporting_manager_id', _myEmployeeUuid!));
          scopedIds = rows.map((r) => r['id'].toString()).toList();
          for (final r in rows) {
            final id = r['id'].toString();
            final name = '${r['first_name'] ?? ''} ${r['last_name'] ?? ''}'.trim();
            empMap[id] = TeamMemberStatus(
              employeeUuid: id,
              employeeCode: (r['employee_code'] ?? '').toString(),
              fullName: name.isEmpty ? (r['employee_code'] ?? 'Employee').toString() : name,
              designation: '',
              department: 'Team',
              state: TeamAttendanceState.absent,
            );
          }
        }
      }

      if (!(isHrOrAdmin && scopeAllDepartments) && scopedIds.isEmpty) {
        approvals = [];
        return;
      }

      final fetchAll = isHrOrAdmin && scopeAllDepartments;

      final results = await Future.wait<List<Map<String, dynamic>>>([
        _safeFetch(() {
          var q = _client
              .from('leave_requests')
              .select('*, leave_types(name, code)')
              .eq('organization_id', orgId)
              .eq('status', 'PENDING');
          if (!fetchAll) q = q.inFilter('employee_id', scopedIds);
          return q.order('created_at', ascending: false).limit(60);
        }),
        _safeFetch(() {
          var q = _client
              .from('attendance_regularizations')
              .select('*')
              .eq('organization_id', orgId)
              .eq('status', 'PENDING');
          if (!fetchAll) q = q.inFilter('employee_id', scopedIds);
          return q.order('created_at', ascending: false).limit(60);
        }),
        _safeFetch(() {
          var q = _client
              .from('overtime_records')
              .select('*')
              .eq('organization_id', orgId)
              .eq('status', 'PENDING');
          if (!fetchAll) q = q.inFilter('employee_id', scopedIds);
          return q.order('created_at', ascending: false).limit(60);
        }),
        _safeFetch(() {
          var q = _client
              .from('employee_requests')
              .select('*')
              .eq('organization_id', orgId)
              .eq('status', 'PENDING')
              .inFilter('request_type', ['WFH', 'WORK_FROM_HOME', 'REMOTE']);
          if (!fetchAll) q = q.inFilter('employee_id', scopedIds);
          return q.order('created_at', ascending: false).limit(60);
        }),
      ]);

      final items = <TeamApprovalItem>[];

      for (final r in results[0]) {
        final empId = (r['employee_id'] ?? '').toString();
        final m = empMap[empId];
        final lt = r['leave_types'] as Map<String, dynamic>?;
        final ltName = (lt?['name'] ?? lt?['code'] ?? 'Leave').toString();
        final days = r['total_days'] ?? r['days_count'] ?? r['days'] ?? '';
        items.add(TeamApprovalItem(
          id: r['id'].toString(),
          kind: ApprovalKind.leave,
          employeeUuid: empId,
          employeeCode: m?.employeeCode ?? '',
          employeeName: m?.fullName ?? (r['employee_name'] ?? 'Employee').toString(),
          department: m?.department ?? 'General',
          headline: '$ltName${days.toString().isNotEmpty ? ' • $days day(s)' : ''}',
          periodLabel: _rangeLabel(r['start_date'], r['end_date']),
          reason: (r['reason'] ?? r['remarks'] ?? '').toString(),
          status: (r['status'] ?? 'PENDING').toString(),
          createdAt: _parseDateTime(r['created_at']),
          sourceTable: 'leave_requests',
          raw: r,
        ));
      }

      for (final r in results[1]) {
        final empId = (r['employee_id'] ?? '').toString();
        final m = empMap[empId];
        final reqDate = (r['attendance_date'] ?? r['date'] ?? '').toString();
        final reqType = (r['regularization_type'] ?? r['request_type'] ?? 'Missed Punch').toString();
        items.add(TeamApprovalItem(
          id: r['id'].toString(),
          kind: ApprovalKind.regularization,
          employeeUuid: empId,
          employeeCode: m?.employeeCode ?? '',
          employeeName: m?.fullName ?? (r['employee_name'] ?? 'Employee').toString(),
          department: m?.department ?? 'General',
          headline: reqType.replaceAll('_', ' '),
          periodLabel: reqDate,
          reason: (r['reason'] ?? r['remarks'] ?? '').toString(),
          status: (r['status'] ?? 'PENDING').toString(),
          createdAt: _parseDateTime(r['created_at']),
          sourceTable: 'attendance_regularizations',
          raw: r,
        ));
      }

      for (final r in results[2]) {
        final empId = (r['employee_id'] ?? '').toString();
        final m = empMap[empId];
        final hrs = r['requested_hours'] ?? r['hours'] ?? r['ot_hours'] ?? '';
        items.add(TeamApprovalItem(
          id: r['id'].toString(),
          kind: ApprovalKind.overtime,
          employeeUuid: empId,
          employeeCode: m?.employeeCode ?? '',
          employeeName: m?.fullName ?? 'Employee',
          department: m?.department ?? 'General',
          headline: 'Overtime${hrs.toString().isNotEmpty ? ' • ${hrs}h' : ''}',
          periodLabel: (r['work_date'] ?? r['attendance_date'] ?? r['date'] ?? '').toString(),
          reason: (r['reason'] ?? r['remarks'] ?? '').toString(),
          status: (r['status'] ?? 'PENDING').toString(),
          createdAt: _parseDateTime(r['created_at']),
          sourceTable: 'overtime_records',
          raw: r,
        ));
      }

      for (final r in results[3]) {
        final empId = (r['employee_id'] ?? '').toString();
        final m = empMap[empId];
        items.add(TeamApprovalItem(
          id: r['id'].toString(),
          kind: ApprovalKind.wfh,
          employeeUuid: empId,
          employeeCode: m?.employeeCode ?? '',
          employeeName: m?.fullName ?? 'Employee',
          department: m?.department ?? 'General',
          headline: 'Work From Home',
          periodLabel: _rangeLabel(r['start_date'] ?? r['request_date'], r['end_date']),
          reason: (r['reason'] ?? r['description'] ?? r['remarks'] ?? '').toString(),
          status: (r['status'] ?? 'PENDING').toString(),
          createdAt: _parseDateTime(r['created_at']),
          sourceTable: 'employee_requests',
          raw: r,
        ));
      }

      items.sort((a, b) {
        final da = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final db = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return db.compareTo(da);
      });

      approvals = items;
      _lastApprovalsSyncAt = DateTime.now();
    } catch (e) {
      secureLog('[TeamRepo] loadApprovals error: $e');
    } finally {
      isApprovalsLoading = false;
      notifyListeners();
    }
  }

  /// Approves or rejects a pending request and notifies the employee via FCM push.
  Future<bool> decideApproval({
    required TeamApprovalItem item,
    required bool approve,
    String remark = '',
  }) async {
    try {
      await _ensureSession();
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final decision = approve ? 'APPROVED' : 'REJECTED';
      final actorId = _myEmployeeUuid ?? _client.auth.currentUser?.id ?? '';

      final payload = <String, dynamic>{
        'status': decision,
        'updated_at': nowIso,
      };

      if (item.sourceTable == 'leave_requests') {
        payload['approved_by'] = actorId.isNotEmpty ? actorId : null;
        payload['approved_at'] = approve ? nowIso : null;
        if (remark.trim().isNotEmpty) {
          payload['manager_remarks'] = remark.trim();
        }
      } else if (item.sourceTable == 'attendance_regularizations') {
        payload['reviewed_by'] = actorId.isNotEmpty ? actorId : null;
        payload['reviewed_at'] = nowIso;
        if (remark.trim().isNotEmpty) {
          payload['manager_remarks'] = remark.trim();
        }
      } else {
        if (remark.trim().isNotEmpty) {
          payload['remarks'] = remark.trim();
        }
      }

      final orgId = _myOrgId;
      if (orgId == null || orgId.isEmpty) {
        lastError = 'Missing organization context';
        notifyListeners();
        return false;
      }

      await _client
          .from(item.sourceTable)
          .update(payload)
          .eq('id', item.id)
          .eq('organization_id', orgId)
          .eq('employee_id', item.employeeUuid);

      // Trigger FCM push notification to the employee (best-effort)
      final statusWord = approve ? 'Approved' : 'Rejected';
      unawaited(PushSenderService.instance.sendToEmployee(
        employeeId: item.employeeUuid,
        title: '${item.kind.label} Request $statusWord',
        body: remark.trim().isNotEmpty
            ? '${item.headline} (${item.periodLabel}) was $statusWord. Note: ${remark.trim()}'
            : '${item.headline} (${item.periodLabel}) was $statusWord.',
        route: item.kind.route,
        data: {
          'organization_id': _myOrgId ?? '',
          'request_id': item.id,
          'decision': decision,
          'type': '${item.kind.name.toUpperCase()}_$decision',
        },
      ));

      approvals.removeWhere((a) => a.id == item.id && a.sourceTable == item.sourceTable);
      notifyListeners();
      // Refresh attendance in case an approved leave/regularization changes today's board
      if (approve) {
        unawaited(loadTeamForDate(selectedDate));
      }
      return true;
    } catch (e) {
      lastError = e.toString();
      secureLog('[TeamRepo] decideApproval error: $e');
      notifyListeners();
      return false;
    }
  }

  /// Fetches recent 7-day attendance history for one team member.
  Future<List<Map<String, dynamic>>> fetchMemberRecentHistory(String employeeUuid) async {
    if (!SupabaseConfig.isConfigured || _myOrgId == null) return [];
    try {
      final today = DateTime.now();
      final from = today.subtract(const Duration(days: 7));
      final fromStr = TeamDateFmt.isoDate(from);
      final toStr = TeamDateFmt.isoDate(today);
      final rows = await _client
          .from('attendance_daily')
          .select('*')
          .eq('organization_id', _myOrgId!)
          .eq('employee_id', employeeUuid)
          .gte('attendance_date', fromStr)
          .lte('attendance_date', toStr)
          .order('attendance_date', ascending: false);
      return List<Map<String, dynamic>>.from(rows);
    } catch (e) {
      secureLog('[TeamRepo] fetchMemberRecentHistory error: $e');
      return [];
    }
  }

  void _scheduleRealtimeRefresh({required bool refreshApprovals}) {
    _realtimeDebounce?.cancel();
    _realtimeDebounce = Timer(const Duration(milliseconds: 1200), () {
      if (!hasTeamAccess) return;
      loadTeamForDate(selectedDate);
      if (refreshApprovals) loadApprovals();
    });
  }

  void _ensureRealtimeSubscribed() {
    if (_realtimeChannel != null || _myOrgId == null) return;
    try {
      final orgId = _myOrgId!;
      _realtimeChannel = _client
          .channel('team-mgmt-$orgId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'attendance_daily',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'organization_id',
              value: orgId,
            ),
            callback: (_) => _scheduleRealtimeRefresh(refreshApprovals: false),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'leave_requests',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'organization_id',
              value: orgId,
            ),
            callback: (_) => _scheduleRealtimeRefresh(refreshApprovals: true),
          )
          .subscribe();
    } catch (e) {
      secureLog('[TeamRepo] realtime subscribe notice: $e');
    }
  }

  void resetOnLogout() {
    _realtimeDebounce?.cancel();
    _realtimeDebounce = null;
    if (_realtimeChannel != null) {
      try {
        _client.removeChannel(_realtimeChannel!);
      } catch (_) {
        try {
          _realtimeChannel?.unsubscribe();
        } catch (_) {}
      }
      _realtimeChannel = null;
    }
    _teamLoadSeq++;
    _lastTeamSyncAt = null;
    _lastApprovalsSyncAt = null;
    hasCheckedAccess = false;
    hasTeamAccess = false;
    isHrOrAdmin = false;
    scopeAllDepartments = false;
    _myEmployeeUuid = null;
    _myOrgId = null;
    members = [];
    approvals = [];
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> _safeFetch(Future<List<dynamic>> Function() fn) async {
    try {
      final rows = await fn();
      return rows.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      secureLog('[TeamRepo] _safeFetch skipped: $e');
      return [];
    }
  }

  DateTime? _parseDateTime(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s)?.toLocal();
  }

  int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.round();
    return int.tryParse(v.toString()) ?? 0;
  }

  TeamAttendanceState _deriveState({
    required String rawStatus,
    required DateTime? checkIn,
    required DateTime? checkOut,
    required int lateMins,
    required bool isOnLeave,
    required bool isPastDay,
  }) {
    if (isOnLeave || rawStatus == 'ON_LEAVE' || rawStatus == 'LEAVE') {
      return TeamAttendanceState.onLeave;
    }
    if (rawStatus == 'WEEK_OFF' || rawStatus == 'WEEKLY_OFF' || rawStatus == 'HOLIDAY') {
      return TeamAttendanceState.weekOff;
    }
    if (checkIn != null && checkOut != null) {
      return lateMins > 0 ? TeamAttendanceState.late : TeamAttendanceState.checkedOut;
    }
    if (checkIn != null && checkOut == null) {
      if (isPastDay) return TeamAttendanceState.missedOut;
      return lateMins > 0 ? TeamAttendanceState.late : TeamAttendanceState.working;
    }
    if (rawStatus == 'PRESENT' || rawStatus == 'LATE') {
      return rawStatus == 'LATE' ? TeamAttendanceState.late : TeamAttendanceState.working;
    }
    return TeamAttendanceState.absent;
  }

  String _friendlySource(String raw) {
    final s = raw.toUpperCase();
    if (s.contains('FACE')) return 'FaceAttend';
    if (s.contains('BIO') || s.contains('ADMS') || s.contains('ESSL')) return 'Biometric';
    if (s.contains('MANUAL')) return 'Manual';
    if (s.contains('MOBILE') || s.contains('APP') || s.contains('GPS')) return 'Mobile';
    return raw.isEmpty ? '' : raw;
  }

  String _rangeLabel(dynamic start, dynamic end) {
    final s = start?.toString() ?? '';
    final e = end?.toString() ?? '';
    if (s.isEmpty) return e;
    if (e.isEmpty || e == s) return s;
    return '$s → $e';
  }
}
