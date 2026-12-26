import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/klarna_tokens.dart';
import '../models/team_models.dart';

class ApprovalActionSheet extends StatefulWidget {
  final TeamApprovalItem item;
  final bool initialApprove;
  final Future<bool> Function(bool approve, String remark) onSubmit;

  const ApprovalActionSheet({
    super.key,
    required this.item,
    required this.initialApprove,
    required this.onSubmit,
  });

  static Future<bool?> show(
    BuildContext context, {
    required TeamApprovalItem item,
    required bool initialApprove,
    required Future<bool> Function(bool approve, String remark) onSubmit,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ApprovalActionSheet(
        item: item,
        initialApprove: initialApprove,
        onSubmit: onSubmit,
      ),
    );
  }

  @override
  State<ApprovalActionSheet> createState() => _ApprovalActionSheetState();
}

class _ApprovalActionSheetState extends State<ApprovalActionSheet> {
  final TextEditingController _remarkCtrl = TextEditingController();
  late bool _isApprove;
  bool _submitting = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _isApprove = widget.initialApprove;
  }

  @override
  void dispose() {
    _remarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final remark = _remarkCtrl.text.trim();
    if (!_isApprove && remark.isEmpty) {
      setState(() => _validationError = 'Please enter a short reason for rejection.');
      return;
    }
    setState(() {
      _validationError = null;
      _submitting = true;
    });

    final ok = await widget.onSubmit(_isApprove, remark);
    if (!mounted) return;
    setState(() => _submitting = false);
    Navigator.pop(context, ok);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final item = widget.item;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _isApprove ? AppColors.mintBg : AppColors.alertBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _isApprove
                      ? CupertinoIcons.check_mark_circled_solid
                      : CupertinoIcons.xmark_circle_fill,
                  color: _isApprove ? AppColors.mintFg : AppColors.alertFg,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isApprove ? 'Approve Request' : 'Reject Request',
                      style: AppTypography.titleLarge,
                    ),
                    Text(
                      '${item.employeeName} • ${item.kind.label}',
                      style: AppTypography.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.scaffoldBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.headline, style: AppTypography.titleMedium),
                if (item.periodLabel.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(item.periodLabel, style: AppTypography.bodySmall),
                ],
                if (item.reason.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '“${item.reason}”',
                    style: AppTypography.bodySmall.copyWith(color: AppColors.textPrimary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Approve')),
                  selected: _isApprove,
                  selectedColor: AppColors.mintBg,
                  onSelected: _submitting ? null : (_) => setState(() {
                    _isApprove = true;
                    _validationError = null;
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Reject')),
                  selected: !_isApprove,
                  selectedColor: AppColors.alertBg,
                  onSelected: _submitting ? null : (_) => setState(() => _isApprove = false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _remarkCtrl,
            maxLines: 2,
            decoration: InputDecoration(
              hintText: _isApprove
                  ? 'Optional remark for employee...'
                  : 'Reason for rejection (required)...',
              errorText: _validationError,
              filled: true,
              fillColor: AppColors.scaffoldBg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _isApprove ? AppColors.primary : AppColors.alertFg,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(
                      _isApprove ? 'Confirm Approval' : 'Confirm Rejection',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
            ),
          ),
        ],
        ),
      ),
    );
  }
}
