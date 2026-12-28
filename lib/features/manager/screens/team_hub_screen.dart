import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/klarna_tokens.dart';
import '../../../widgets/core/app_card.dart';
import '../models/team_models.dart';
import '../repositories/team_management_repo.dart';
import 'team_approvals_screen.dart';
import 'team_attendance_log_screen.dart';
import 'team_member_detail_screen.dart';

class TeamHubScreen extends StatefulWidget {
  const TeamHubScreen({super.key});

  @override
  State<TeamHubScreen> createState() => _TeamHubScreenState();
}

class _TeamHubScreenState extends State<TeamHubScreen> {
  final TeamManagementRepo _repo = TeamManagementRepo.instance;
  String _selectedDepartment = 'ALL';
  String _selectedFilter = 'ALL';
  String _search = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _repo.checkAccess();
    });
  }

  String _fmtTime(DateTime? dt) => TeamDateFmt.time12h(dt);

  List<TeamMemberStatus> _filteredMembers() {
    return _repo.orderedMembers.where((m) {
      if (_selectedDepartment != 'ALL' && m.department != _selectedDepartment) {
        return false;
      }
      if (_selectedFilter == 'PRESENT' && !m.isPresentOrLate) return false;
      if (_selectedFilter == 'LATE' && m.state != TeamAttendanceState.late) return false;
      if (_selectedFilter == 'ABSENT' &&
          m.state != TeamAttendanceState.absent &&
          m.state != TeamAttendanceState.missedOut) {
        return false;
      }
      if (_selectedFilter == 'LEAVE' && m.state != TeamAttendanceState.onLeave) return false;

      if (_search.trim().isNotEmpty) {
        final q = _search.trim().toLowerCase();
        final match = m.fullName.toLowerCase().contains(q) ||
            m.employeeCode.toLowerCase().contains(q) ||
            m.department.toLowerCase().contains(q) ||
            m.designation.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final s = _repo.summary;
        final filtered = _filteredMembers();

        // Group filtered list by department while preserving alphabetical + priority sort order
        final grouped = <String, List<TeamMemberStatus>>{};
        for (final m in filtered) {
          grouped.putIfAbsent(m.department, () => []).add(m);
        }

        return Scaffold(
          backgroundColor: AppColors.scaffoldBg,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(CupertinoIcons.back, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              _repo.isHrOrAdmin && _repo.scopeAllDepartments ? 'All Departments' : 'My Team Hub',
              style: AppTypography.titleLarge,
            ),
            actions: [
              IconButton(
                tooltip: 'Attendance Log',
                icon: const Icon(CupertinoIcons.calendar, color: AppColors.textPrimary),
                onPressed: () => Navigator.push(
                  context,
                  CupertinoPageRoute(builder: (_) => const TeamAttendanceLogScreen()),
                ),
              ),
              Stack(
                children: [
                  IconButton(
                    tooltip: 'Approvals',
                    icon: const Icon(CupertinoIcons.tray_fill, color: AppColors.textPrimary),
                    onPressed: () => Navigator.push(
                      context,
                      CupertinoPageRoute(builder: (_) => const TeamApprovalsScreen()),
                    ),
                  ),
                  if (s.pendingApprovals > 0)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.alertFg,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${s.pendingApprovals}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          body: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async {
              await Future.wait([
                _repo.loadTeamForDate(_repo.selectedDate, forceRefresh: true),
                _repo.loadApprovals(forceRefresh: true),
              ]);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                4,
                AppSpacing.screenHorizontal,
                32,
              ),
              children: [
                if (_repo.isHrOrAdmin) ...[
                  AppCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      children: [
                        const Icon(CupertinoIcons.building_2_fill, size: 16, color: AppColors.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _repo.scopeAllDepartments
                                ? 'Viewing all departments (HR/Admin)'
                                : 'Viewing my assigned team only',
                            style: AppTypography.bodySmall.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Switch.adaptive(
                          value: _repo.scopeAllDepartments,
                          activeTrackColor: AppColors.primary,
                          onChanged: (v) => _repo.toggleScopeAllDepartments(v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                // KPI Strip
                Row(
                  children: [
                    _KpiCard(
                      label: 'Present',
                      count: s.present,
                      bg: AppColors.mintBg,
                      fg: AppColors.mintFg,
                      selected: _selectedFilter == 'PRESENT',
                      onTap: () => setState(() =>
                          _selectedFilter = _selectedFilter == 'PRESENT' ? 'ALL' : 'PRESENT'),
                    ),
                    const SizedBox(width: 8),
                    _KpiCard(
                      label: 'Late',
                      count: s.late,
                      bg: AppColors.peachBg,
                      fg: AppColors.peachFg,
                      selected: _selectedFilter == 'LATE',
                      onTap: () => setState(
                          () => _selectedFilter = _selectedFilter == 'LATE' ? 'ALL' : 'LATE'),
                    ),
                    const SizedBox(width: 8),
                    _KpiCard(
                      label: 'Absent',
                      count: s.absent + s.missedOut,
                      bg: AppColors.alertBg,
                      fg: AppColors.alertFg,
                      selected: _selectedFilter == 'ABSENT',
                      onTap: () => setState(
                          () => _selectedFilter = _selectedFilter == 'ABSENT' ? 'ALL' : 'ABSENT'),
                    ),
                    const SizedBox(width: 8),
                    _KpiCard(
                      label: 'Leave',
                      count: s.onLeave,
                      bg: AppColors.lavenderBg,
                      fg: AppColors.lavenderFg,
                      selected: _selectedFilter == 'LEAVE',
                      onTap: () => setState(
                          () => _selectedFilter = _selectedFilter == 'LEAVE' ? 'ALL' : 'LEAVE'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Search Bar
                TextField(
                  onChanged: (v) => setState(() => _search = v),
                  decoration: InputDecoration(
                    hintText: 'Search employee name, ID, or department...',
                    prefixIcon: const Icon(CupertinoIcons.search, size: 18),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (_repo.departments.length > 1) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _DeptChip(
                          label: 'All (${s.total})',
                          selected: _selectedDepartment == 'ALL',
                          onTap: () => setState(() => _selectedDepartment = 'ALL'),
                        ),
                        ..._repo.departments.map((d) => _DeptChip(
                              label: d,
                              selected: _selectedDepartment == d,
                              onTap: () => setState(() => _selectedDepartment = d),
                            )),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (_repo.isLoading && _repo.members.isEmpty)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(color: AppColors.primary),
                    ),
                  )
                else if (filtered.isEmpty)
                  AppCard(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Column(
                        children: [
                          const Icon(CupertinoIcons.person_2, size: 36, color: AppColors.textMuted),
                          const SizedBox(height: 8),
                          Text(
                            _repo.members.isEmpty
                                ? 'No employees assigned to you yet.'
                                : 'No team members match this filter.',
                            style: AppTypography.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ...grouped.entries.map((entry) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 4, top: 6, bottom: 8),
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  entry.key.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.caption.copyWith(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '${entry.value.length}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        ...entry.value.map((m) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: AppCard(
                                padding: const EdgeInsets.all(12),
                                onTap: () => Navigator.push(
                                  context,
                                  CupertinoPageRoute(
                                    builder: (_) => TeamMemberDetailScreen(member: m),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 20,
                                      backgroundColor: m.state.bgColor,
                                      child: Text(
                                        m.initials,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: m.state.fgColor,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  m.fullName,
                                                  style: AppTypography.titleMedium,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: m.state.bgColor,
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  m.state.label,
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: m.state.fgColor,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${m.employeeCode} • ${m.designation}',
                                            style: AppTypography.caption.copyWith(
                                              color: AppColors.textMuted,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 10,
                                            runSpacing: 4,
                                            children: [
                                              Text(
                                                'IN: ${_fmtTime(m.checkInTime)}',
                                                style: AppTypography.caption.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                              Text(
                                                'OUT: ${_fmtTime(m.checkOutTime)}',
                                                style: AppTypography.caption.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                              if (m.punchSource.isNotEmpty)
                                                Text(
                                                  '• ${m.punchSource}',
                                                  style: AppTypography.caption.copyWith(
                                                    color: AppColors.primary,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              if (m.workedMinutes > 0)
                                                Text(
                                                  '• ${m.workedDurationLabel}',
                                                  style: AppTypography.caption.copyWith(
                                                    color: AppColors.textMuted,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )),
                        const SizedBox(height: 4),
                      ],
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String label;
  final int count;
  final Color bg;
  final Color fg;
  final bool selected;
  final VoidCallback onTap;

  const _KpiCard({
    required this.label,
    required this.count,
    required this.bg,
    required this.fg,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? fg : Colors.transparent,
              width: 1.6,
            ),
          ),
          child: Column(
            children: [
              Text(
                '$count',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeptChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DeptChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        selected: selected,
        selectedColor: AppColors.mintBg,
        onSelected: (_) => onTap(),
      ),
    );
  }
}
