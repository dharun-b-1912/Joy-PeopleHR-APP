import 'package:flutter/cupertino.dart';
import '../../../core/theme/klarna_tokens.dart';
import '../../../widgets/core/app_card.dart';
import '../repositories/team_management_repo.dart';
import '../screens/team_approvals_screen.dart';
import '../screens/team_hub_screen.dart';

/// Compact live manager/TL/supervisor overview card rendered on the Home screen.
/// Automatically hides itself for regular employees with zero direct reports.
class TeamHomeSummaryCard extends StatefulWidget {
  const TeamHomeSummaryCard({super.key});

  @override
  State<TeamHomeSummaryCard> createState() => _TeamHomeSummaryCardState();
}

class _TeamHomeSummaryCardState extends State<TeamHomeSummaryCard> {
  final TeamManagementRepo _repo = TeamManagementRepo.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _repo.checkAccess();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        if (!_repo.hasTeamAccess) return const SizedBox.shrink();

        final s = _repo.summary;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            padding: const EdgeInsets.all(14),
            onTap: () => Navigator.push(
              context,
              CupertinoPageRoute(builder: (_) => const TeamHubScreen()),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.mintBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        CupertinoIcons.person_3_fill,
                        color: AppColors.primary,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _repo.isHrOrAdmin && _repo.scopeAllDepartments
                                ? 'Organization Today'
                                : 'My Team Today',
                            style: AppTypography.titleMedium,
                          ),
                          Text(
                            '${s.total} assigned • Live status',
                            style: AppTypography.caption.copyWith(color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    if (s.pendingApprovals > 0)
                      GestureDetector(
                        onTap: () => Navigator.push(
                          context,
                          CupertinoPageRoute(builder: (_) => const TeamApprovalsScreen()),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.peachBg,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '${s.pendingApprovals} Pending',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.peachFg,
                            ),
                          ),
                        ),
                      )
                    else
                      const Icon(
                        CupertinoIcons.chevron_forward,
                        size: 16,
                        color: AppColors.textMuted,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _MiniMetric(label: 'Present', value: s.present, color: AppColors.mintFg, bg: AppColors.mintBg),
                    const SizedBox(width: 8),
                    _MiniMetric(label: 'Late', value: s.late, color: AppColors.peachFg, bg: AppColors.peachBg),
                    const SizedBox(width: 8),
                    _MiniMetric(label: 'Absent', value: s.absent, color: AppColors.alertFg, bg: AppColors.alertBg),
                    const SizedBox(width: 8),
                    _MiniMetric(label: 'Leave', value: s.onLeave, color: AppColors.lavenderFg, bg: AppColors.lavenderBg),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MiniMetric extends StatelessWidget {
  final String label;
  final int value;
  final Color color;
  final Color bg;

  const _MiniMetric({
    required this.label,
    required this.value,
    required this.color,
    required this.bg,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              '$value',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: color,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: color.withValues(alpha: 0.85),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
