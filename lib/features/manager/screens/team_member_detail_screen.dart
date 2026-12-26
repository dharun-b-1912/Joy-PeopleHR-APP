import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/klarna_tokens.dart';
import '../../../widgets/core/app_card.dart';
import '../models/team_models.dart';
import '../repositories/team_management_repo.dart';

class TeamMemberDetailScreen extends StatefulWidget {
  final TeamMemberStatus member;

  const TeamMemberDetailScreen({super.key, required this.member});

  @override
  State<TeamMemberDetailScreen> createState() => _TeamMemberDetailScreenState();
}

class _TeamMemberDetailScreenState extends State<TeamMemberDetailScreen> {
  final TeamManagementRepo _repo = TeamManagementRepo.instance;
  List<Map<String, dynamic>> _history = [];
  bool _loadingHistory = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final rows = await _repo.fetchMemberRecentHistory(widget.member.employeeUuid);
    if (!mounted) return;
    setState(() {
      _history = rows;
      _loadingHistory = false;
    });
  }

  String _fmtTime(DateTime? dt) => TeamDateFmt.time12h(dt);

  Future<void> _callMember() async {
    final phone = widget.member.phone?.trim() ?? '';
    if (phone.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.member;

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(CupertinoIcons.back, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Member Details', style: AppTypography.titleLarge),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          8,
          AppSpacing.screenHorizontal,
          32,
        ),
        children: [
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: AppColors.mintBg,
                  child: Text(
                    m.initials,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.fullName, style: AppTypography.titleLarge),
                      const SizedBox(height: 2),
                      Text(
                        '${m.employeeCode} • ${m.designation}',
                        style: AppTypography.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _Tag(label: m.department, bg: AppColors.skyBg, fg: AppColors.skyFg),
                          _Tag(label: m.state.label, bg: m.state.bgColor, fg: m.state.fgColor),
                          if (m.biometricPin != null && m.biometricPin!.isNotEmpty)
                            _Tag(
                              label: 'PIN ${m.biometricPin}',
                              bg: AppColors.scaffoldBg,
                              fg: AppColors.textMuted,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (m.phone != null && m.phone!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: BorderSide(color: AppColors.primary.withValues(alpha: 0.3)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _callMember,
                icon: const Icon(CupertinoIcons.phone_fill, size: 16),
                label: Text('Call ${m.phone}'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text('SELECTED DAY SUMMARY', style: _sectionLabelStyle),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    _InfoTile(label: 'Check-In', value: _fmtTime(m.checkInTime)),
                    _InfoTile(label: 'Check-Out', value: _fmtTime(m.checkOutTime)),
                    _InfoTile(label: 'Net Work', value: m.workedDurationLabel),
                  ],
                ),
                const Divider(height: 22),
                Row(
                  children: [
                    _InfoTile(
                      label: 'Source',
                      value: m.punchSource.isEmpty ? '—' : m.punchSource,
                    ),
                    _InfoTile(
                      label: 'Late',
                      value: m.lateMinutes > 0 ? '${m.lateMinutes}m' : 'On Time',
                    ),
                    _InfoTile(
                      label: 'Overtime',
                      value: m.overtimeLabel.isEmpty ? '—' : m.overtimeLabel,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text('RECENT 7-DAY HISTORY', style: _sectionLabelStyle),
          const SizedBox(height: 8),
          if (_loadingHistory)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
              ),
            )
          else if (_history.isEmpty)
            AppCard(
              padding: const EdgeInsets.all(18),
              child: Center(
                child: Text(
                  'No attendance logs found in the last 7 days.',
                  style: AppTypography.bodySmall,
                ),
              ),
            )
          else
            ..._history.map((row) {
              final d = (row['attendance_date'] ?? '').toString();
              final st = (row['status'] ?? row['attendance_status'] ?? '—').toString();
              final inDt = DateTime.tryParse(
                (row['check_in_at'] ?? row['first_in_at'] ?? row['check_in_time'] ?? '').toString(),
              )?.toLocal();
              final outDt = DateTime.tryParse(
                (row['check_out_at'] ?? row['last_out_at'] ?? row['check_out_time'] ?? '').toString(),
              )?.toLocal();
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(d, style: AppTypography.titleMedium),
                            const SizedBox(height: 2),
                            Text(
                              'IN ${_fmtTime(inDt)}  •  OUT ${_fmtTime(outDt)}',
                              style: AppTypography.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      _Tag(
                        label: st.replaceAll('_', ' '),
                        bg: st.toUpperCase().contains('ABSENT')
                            ? AppColors.alertBg
                            : st.toUpperCase().contains('LEAVE')
                                ? AppColors.lavenderBg
                                : AppColors.mintBg,
                        fg: st.toUpperCase().contains('ABSENT')
                            ? AppColors.alertFg
                            : st.toUpperCase().contains('LEAVE')
                                ? AppColors.lavenderFg
                                : AppColors.mintFg,
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

final TextStyle _sectionLabelStyle = AppTypography.caption.copyWith(
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: 1.0,
  color: AppColors.textMuted,
);

class _Tag extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _Tag({required this.label, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final String label;
  final String value;

  const _InfoTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppTypography.titleMedium.copyWith(fontSize: 13.5),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
