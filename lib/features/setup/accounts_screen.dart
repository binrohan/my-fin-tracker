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
import '../../ui/widgets.dart';
import 'fund_editor.dart';

String accountTypeLabel(AccountType t) => switch (t) {
  AccountType.bank => 'Bank',
  AccountType.cash => 'Cash',
  AccountType.wallet => 'Mobile wallet',
  AccountType.investment => 'Investment',
  AccountType.person => 'Person',
};

/// Where money is (accounts) and what it is for (savings pots and goals).
class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Accounts & pots')),
      body: LedgerBuilder(
        builder: (context, ledger) {
          final status = StatusColors.of(context);
          TextStyle? archivedStyle(bool archived) => archived
              ? TextStyle(color: status.muted, decoration: TextDecoration.lineThrough)
              : null;
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Label('Where money is'),
              ),
              for (final a in ledger.accounts.values)
                ListTile(
                  title: Text(a.name, style: archivedStyle(a.archived)),
                  subtitle: Text(accountTypeLabel(a.type)),
                  trailing: Money(ledger.accountBalance(a.id)),
                  onTap: () => _editAccount(context, ref, ledger, a),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _editAccount(context, ref, ledger, null),
                    icon: const Icon(Icons.add),
                    label: const Text('Add account'),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Label('What money is for'),
              ),
              for (final f in ledger.funds.values)
                ListTile(
                  title: Text(f.name, style: archivedStyle(f.archived)),
                  subtitle: Text(
                    [
                      fundKindLabel(f.kind),
                      if (f.targetAmount != null) 'target ${formatTaka(f.targetAmount!)}',
                      if (f.targetDate != null) 'by ${DateFormat.yMMM().format(f.targetDate!)}',
                    ].join(' · '),
                  ),
                  trailing: Money(ledger.fundBalance(f.id, liquidOnly: false)),
                  onTap: () => showFundEditor(context, ref, ledger, f),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: () =>
                          showFundEditor(context, ref, ledger, null, kind: FundKind.goal),
                      icon: const Icon(Icons.flag_outlined),
                      label: const Text('Add goal'),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          showFundEditor(context, ref, ledger, null, kind: FundKind.savings),
                      icon: const Icon(Icons.savings_outlined),
                      label: const Text('Add savings pot'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editAccount(BuildContext context, WidgetRef ref, Ledger ledger, Account? a) async {
    final setup = ref.read(setupRepositoryProvider);
    final name = TextEditingController(text: a?.name);
    var type = a?.type ?? AccountType.bank;
    var archived = a?.archived ?? false;
    final balance = a == null ? 0 : ledger.accountBalance(a.id);

    final ok = await showModalBottomSheet<bool>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => SheetBody(
          title: a == null ? 'New account' : 'Edit account',
          children: [
            TextField(
              controller: name,
              autofocus: a == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
            ),
            if (a == null)
              DropdownButtonFormField<AccountType>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
                items: [
                  for (final t in AccountType.values)
                    DropdownMenuItem(value: t, child: Text(accountTypeLabel(t))),
                ],
                onChanged: (v) => setState(() => type = v!),
              ),
            if (a != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Archived'),
                subtitle: Text(
                  balance == 0
                      ? 'Hide from pickers; history stays'
                      : 'Only possible when the balance is ৳0 (now ${formatTaka(balance)})',
                ),
                value: archived,
                onChanged: balance == 0 || archived ? (v) => setState(() => archived = v) : null,
              ),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    if (a == null) {
      await setup.addAccount(name.text, type);
    } else {
      await setup.updateAccount(a.id, name: name.text, archived: archived);
    }
  }
}
