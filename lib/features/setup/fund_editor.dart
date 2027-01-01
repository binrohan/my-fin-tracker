import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../data/database.dart';
import '../../ledger/enums.dart';
import '../../ledger/ledger.dart';
import '../../ui/forms.dart';

String fundKindLabel(FundKind k) => switch (k) {
  FundKind.spending => 'This month',
  FundKind.savings => 'Savings pot',
  FundKind.goal => 'Goal',
  FundKind.investment => 'Investments',
  FundKind.nextMonth => 'Income for next month',
  FundKind.unplanned => 'Floating',
};

enum FundEdit { saved, deleted }

/// Adds a pot or goal, or edits [f]: name, a goal's target amount and date,
/// archived. One never used can be deleted. Null when nothing was done.
Future<FundEdit?> showFundEditor(
  BuildContext context,
  WidgetRef ref,
  Ledger ledger,
  Fund? f, {
  FundKind kind = FundKind.goal,
}) async {
  final setup = ref.read(setupRepositoryProvider);
  kind = f?.kind ?? kind;
  final name = TextEditingController(text: f?.name);
  final target = TextEditingController(text: amountText(f?.targetAmount ?? 0));
  DateTime? targetDate = f?.targetDate;
  var archived = f?.archived ?? false;
  final balance = f == null ? 0 : ledger.fundBalance(f.id, liquidOnly: false);
  final canArchive = f != null && f.kind != FundKind.spending;
  final canDelete = f != null && (f.kind == FundKind.savings || f.kind == FundKind.goal);
  final use = f == null ? null : ledger.fundUse(f.id);
  final inPlan = use == FundUse.plan;

  final done = await showModalBottomSheet<FundEdit>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => SheetBody(
        title: f == null ? 'New ${fundKindLabel(kind).toLowerCase()}' : 'Edit ${f.name}',
        children: [
          TextField(
            controller: name,
            autofocus: f == null,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Name',
              hintText: kind == FundKind.goal ? 'e.g. New Laptop' : null,
              border: const OutlineInputBorder(),
            ),
          ),
          if (kind == FundKind.goal) ...[
            AmountField(controller: target, label: 'Target amount'),
            PickerField(
              label: 'Target date (optional)',
              value: targetDate == null ? 'No date' : DateFormat.yMMMd().format(targetDate!),
              onTap: () async {
                final now = DateTime.now();
                final picked = await showDatePicker(
                  context: context,
                  initialDate: targetDate ?? DateTime(now.year + 1, now.month, now.day),
                  firstDate: DateTime(now.year - 1),
                  lastDate: DateTime(now.year + 30),
                );
                if (picked != null) setState(() => targetDate = picked);
              },
            ),
          ],
          if (canArchive)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Archived'),
              subtitle: Text(
                balance != 0
                    ? 'Only possible when it holds ৳0 (now ${formatTaka(balance)})'
                    : inPlan
                    ? 'Your Monthly plan sends money here: take it out of the plan first'
                    : 'Hide from pickers; history stays',
              ),
              value: archived,
              onChanged: (balance == 0 && !inPlan) || archived
                  ? (v) => setState(() => archived = v)
                  : null,
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, FundEdit.saved),
            child: const Text('Save'),
          ),
          if (canDelete) ...[
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: StatusColors.of(context).bad),
              onPressed: use != null
                  ? null
                  : () async {
                      if (await _confirmDelete(context, f) && context.mounted) {
                        Navigator.pop(context, FundEdit.deleted);
                      }
                    },
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
            ),
            if (use != null)
              Text(switch (use) {
                FundUse.history =>
                  "It has history, so it can't be deleted: archive it once it holds ৳0.",
                FundUse.plan => 'Your Monthly plan sends money here, so it can\'t be deleted.',
                FundUse.section =>
                  'A section sends its unused budget here, so it can\'t be deleted.',
              }, style: TextStyle(color: StatusColors.of(context).muted, fontSize: 13)),
          ],
        ],
      ),
    ),
  );
  if (done == FundEdit.deleted) {
    return await setup.deleteFund(f!.id) ? FundEdit.deleted : null;
  }
  if (done == null || name.text.trim().isEmpty) return null;
  final amount = parseTaka(target.text);
  final targetValue = kind == FundKind.goal && amount != null && amount > 0 ? amount : null;
  if (f == null) {
    await setup.addFund(name.text, kind, target: targetValue, targetDate: targetDate);
  } else {
    await setup.updateFund(
      f.id,
      name: name.text,
      target: kind == FundKind.goal ? Value(targetValue) : const Value.absent(),
      targetDate: kind == FundKind.goal ? Value(targetDate) : const Value.absent(),
      archived: canArchive ? archived : null,
    );
  }
  return FundEdit.saved;
}

Future<bool> _confirmDelete(BuildContext context, Fund f) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${f.name}?'),
        content: const Text('It was never used, so no entry or money is lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    ) ??
    false;
