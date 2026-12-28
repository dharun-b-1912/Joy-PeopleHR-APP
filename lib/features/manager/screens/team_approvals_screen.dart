import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/klarna_tokens.dart';
import '../../../widgets/core/app_card.dart';
import '../models/team_models.dart';
import '../repositories/team_management_repo.dart';
import '../widgets/approval_action_sheet.dart';

class TeamApprovalsScreen extends StatefulWidget {
  const TeamApprovalsScreen({super.key});

  @override
  State<TeamApprovalsScreen> createState() => _TeamApprovalsScreenState();
}

class _TeamApprovalsScreenState extends State<TeamApprovalsScreen> {
  final TeamManagementRepo _repo = TeamManagementRepo.instance;
  ApprovalKind? _filter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _repo.loadApprovals();
    });
  }

  Future<void> _handleDecision(TeamApprovalItem item, bool approve) async {
    final result = await ApprovalActionSheet.show(
      context,
      item: item,
      initialApprove: approve,
      onSubmit: (isApprove, remark) => _repo.decideApproval(
        item: item,
        approve: isApprove,
        remark: remark,
      ),
    );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result
              ? '${item.kind.label} request updated successfully.'
              : 'Could not update request. Please try again.',
        ),
        backgroundColor: result ? AppColors.primary : AppColors.alertFg,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final items = _filter == null
            ? _repo.approvals
            : _repo.approvals.where((a) => a.kind == _filter).toList();

        return Scaffold(
          backgroundColor: AppColors.scaffoldBg,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(CupertinoIcons.back, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text('Approvals Inbox', style: AppTypography.titleLarge),
            actions: [
              IconButton(
                icon: const Icon(CupertinoIcons.refresh, color: AppColors.textPrimary),
                onPressed: () => _repo.loadApprovals(forceRefresh: true),
              ),
            ],
          ),
          body: Column(
            children: [
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenHorizontal),
                  children: [
                    _FilterChip(
                      label: 'All (${_repo.approvals.length})',
                      selected: _filter == null,
                      onTap: () => setState(() => _filter = null),
                    ),
                    ...ApprovalKind.values.map((k) {
                      final count = _repo.approvals.where((a) => a.kind == k).length;
                      return _FilterChip(
                        label: '${k.label} ($count)',
                        selected: _filter == k,
                        onTap: () => setState(() => _filter = k),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.primary,
                  onRefresh: () => _repo.loadApprovals(forceRefresh: true),
                  child: _repo.isApprovalsLoading && _repo.approvals.isEmpty
                      ? const Center(
                          child: CircularProgressIndicator(color: AppColors.primary),
                        )
                      : items.isEmpty
                          ? ListView(
                              children: [
                                const SizedBox(height: 80),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 24),
                                  child: AppCard(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      children: [
                                        const Icon(
                                          CupertinoIcons.checkmark_seal_fill,
                                          size: 40,
                                          color: AppColors.primary,
                                        ),
                                        const SizedBox(height: 10),
                                        Text('All Caught Up', style: AppTypography.titleMedium),
                                        const SizedBox(height: 4),
                                        Text(
                                          'No pending approval requests for your team right now.',
                                          style: AppTypography.bodySmall,
                                          textAlign: TextAlign.center,
                                        ),
                                      ],
                                    ),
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
                              itemCount: items.length,
                              itemBuilder: (context, index) {
                                final item = items[index];
                                final createdStr = TeamDateFmt.shortDateTime(item.createdAt);

                                return Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  child: AppCard(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            CircleAvatar(
                                              radius: 19,
                                              backgroundColor: item.kind.bgColor,
                                              child: Text(
                                                item.initials,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: item.kind.fgColor,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    item.employeeName,
                                                    style: AppTypography.titleMedium,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                  Text(
                                                    '${item.employeeCode.isNotEmpty ? '${item.employeeCode} • ' : ''}${item.department}',
                                                    style: AppTypography.caption.copyWith(
                                                      color: AppColors.textMuted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: item.kind.bgColor,
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                item.kind.label,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: item.kind.fgColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          item.headline,
                                          style: AppTypography.bodySmall.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                        if (item.periodLabel.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            '${item.periodLabel}${createdStr.isNotEmpty ? '  •  Requested $createdStr' : ''}',
                                            style: AppTypography.caption.copyWith(
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                        ],
                                        if (item.reason.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            item.reason,
                                            style: AppTypography.bodySmall,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                        const SizedBox(height: 12),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: OutlinedButton(
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: AppColors.alertFg,
                                                  side: BorderSide(
                                                    color: AppColors.alertFg.withValues(alpha: 0.35),
                                                  ),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(12),
                                                  ),
                                                ),
                                                onPressed: () => _handleDecision(item, false),
                                                child: const Text(
                                                  'Reject',
                                                  style: TextStyle(fontWeight: FontWeight.w700),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: ElevatedButton(
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: AppColors.primary,
                                                  foregroundColor: Colors.white,
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(12),
                                                  ),
                                                ),
                                                onPressed: () => _handleDecision(item, true),
                                                child: const Text(
                                                  'Approve',
                                                  style: TextStyle(fontWeight: FontWeight.w700),
                                                ),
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

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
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
