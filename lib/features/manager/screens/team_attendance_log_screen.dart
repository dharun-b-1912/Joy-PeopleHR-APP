import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/klarna_tokens.dart';
import '../../../widgets/core/app_card.dart';
import '../models/team_models.dart';
import '../repositories/team_management_repo.dart';
import 'team_member_detail_screen.dart';

class TeamAttendanceLogScreen extends StatefulWidget {
  const TeamAttendanceLogScreen({super.key});

  @override
  State<TeamAttendanceLogScreen> createState() => _TeamAttendanceLogScreenState();
}

class _TeamAttendanceLogScreenState extends State<TeamAttendanceLogScreen> {
  final TeamManagementRepo _repo = TeamManagementRepo.instance;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _repo.selectedDate.isAfter(now) ? now : _repo.selectedDate,
      firstDate: now.subtract(const Duration(days: 120)),
      lastDate: now,
    );
    if (picked != null) {
      await _repo.loadTeamForDate(picked);
    }
  }

  void _shiftDay(int delta) {
    final next = _repo.selectedDate.add(Duration(days: delta));
    final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    if (next.isAfter(today)) return;
    _repo.loadTeamForDate(next);
  }

  String _fmtTime(DateTime? dt) => TeamDateFmt.time12h(dt);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final dateLabel = TeamDateFmt.dayHeader(_repo.selectedDate);
        final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
        final isToday = !_repo.selectedDate.isBefore(today);
        final list = _repo.orderedMembers;
        final s = _repo.summary;

        return Scaffold(
          backgroundColor: AppColors.scaffoldBg,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(CupertinoIcons.back, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text('Team Attendance Log', style: AppTypography.titleLarge),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenHorizontal),
                child: AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(CupertinoIcons.chevron_left, size: 18),
                        onPressed: () => _shiftDay(-1),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: _pickDate,
                          child: Center(
                            child: Text(
                              dateLabel,
                              style: AppTypography.titleMedium,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          CupertinoIcons.chevron_right,
                          size: 18,
                          color: isToday ? AppColors.textMuted.withValues(alpha: 0.35) : AppColors.textPrimary,
                        ),
                        onPressed: isToday ? null : () => _shiftDay(1),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenHorizontal),
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    '${s.present} Present  •  ${s.late} Late  •  ${s.absent} Absent  •  ${s.onLeave} Leave',
                    style: AppTypography.caption.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMuted,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.primary,
                  onRefresh: () => _repo.loadTeamForDate(_repo.selectedDate),
                  child: _repo.isLoading
                      ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                      : list.isEmpty
                          ? ListView(
                              children: [
                                const SizedBox(height: 80),
                                Center(
                                  child: Text(
                                    'No attendance records for this date.',
                                    style: AppTypography.bodySmall,
                                  ),
                                ),
                              ],
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.screenHorizontal,
                                4,
                                AppSpacing.screenHorizontal,
                                32,
                              ),
                              itemCount: list.length,
                              itemBuilder: (context, index) {
                                final m = list[index];
                                return Container(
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
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                m.fullName,
                                                style: AppTypography.titleMedium,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              Text(
                                                '${m.employeeCode} • ${m.department}',
                                                style: AppTypography.caption.copyWith(
                                                  color: AppColors.textMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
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
                                            const SizedBox(height: 4),
                                            Text(
                                              '${_fmtTime(m.checkInTime)} – ${_fmtTime(m.checkOutTime)}',
                                              style: AppTypography.caption.copyWith(
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
