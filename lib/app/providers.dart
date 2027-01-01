import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device.dart';
import '../core/period.dart';
import '../data/database.dart';
import '../data/ledger_repository.dart';
import '../data/receipts.dart';
import '../data/sms_inbox.dart';
import '../data/setup_repository.dart';
import '../ledger/ledger.dart';
import '../ledger/sms.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final repositoryProvider = Provider<LedgerRepository>(
  (ref) => LedgerRepository(ref.watch(databaseProvider)),
);

/// The whole ledger, recalculated after every change. Screens watch this,
/// so every figure updates the moment an entry is added. A new month's
/// income shows as held until the month before is closed.
final ledgerProvider = StreamProvider<Ledger>(
  (ref) =>
      Ledger.watch(ref.watch(databaseProvider))
          .map((ledger) => ledger.untilClosed(ref.read(todayProvider))),
);

final todayProvider = Provider<DateTime>((ref) => dateOnly(DateTime.now()));

/// The day money work in the open month is dated: today, or the last day of
/// a finished month that is not closed yet (`Ledger.bookDay`).
final bookDayProvider = Provider<DateTime>((ref) {
  final today = ref.watch(todayProvider);
  return ref.watch(ledgerProvider).value?.bookDay(today) ?? today;
});

final setupRepositoryProvider = Provider<SetupRepository>(
  (ref) => SetupRepository(ref.watch(databaseProvider)),
);

final receiptStoreProvider = FutureProvider<ReceiptStore>((ref) => ReceiptStore.onDevice());

/// Messages from the inbox since SMS suggestions were turned on. Read
/// again when the app comes back to the front.
final smsInboxProvider = FutureProvider<List<SmsMessage>>((ref) async {
  final since = await ref.watch(
    ledgerProvider.selectAsync(
      (l) => l.settings[smsOnSetting] == 'true' ? l.settings[smsSinceSetting] : null,
    ),
  );
  final from = DateTime.tryParse(since ?? '');
  // Bank and bKash messages are read on the phone only.
  if (!isAndroid || from == null || !await SmsInbox.hasPermission()) return const [];
  return SmsInbox.read(from);
});

/// Money messages waiting to be added or dismissed.
final smsSuggestionsProvider = Provider<List<SmsSuggestion>>((ref) {
  final ledger = ref.watch(ledgerProvider).value;
  final inbox = ref.watch(smsInboxProvider).value;
  if (ledger == null || inbox == null || ledger.settings[smsOnSetting] != 'true') return const [];
  return smsSuggestions(ledger, inbox);
});
