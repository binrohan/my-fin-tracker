# Architecture

## Money model (lib/ledger/ledger.dart)
- Every entry is a set of **postings** on (account, fund) pairs; amounts are integer **poisha**.
  Balances are always computed from postings, never stored. `Ledger.load(db)` is a snapshot;
  `ledgerProvider` re-emits on every table change.
- **Accounts** = where money is: bank, cash, wallet (liquid), investment, person (loans).
- **Funds (pots)** = what it's for: spending (exactly one), savings, goal, investment, nextMonth.
  The first savings fund (Monthly Savings) is "savings"; other savings funds + goals are
  "saved for things" (`MoneyOutline` in features/home/money_details_screen.dart).
- Entry types: opening, income, expense, move, borrow, repay, lend, collect, charge, adjust, release.
- `summary(Period)` → `PeriodSummary` (leftToSpend = Spending fund balance, budget, budgetLeft,
  unplanned = leftToSpend − budgetLeft, carriedForward, released, heldForNext…).
- `FreeToSpend.of(ledger, today)`: leftToSpend − unpaid fixed bills − slot money (Home headline,
  widgets).

## Budgets
- Table `budgets` (year, month, category): the latest row at or before a month applies.
- A section with its own budget keeps it; otherwise it is the sum of its subsections.
- Month-only changes: `budget_moves` (category → category), slots (categories with
  slotYear/slotMonth; `dueDay` = likely spend day), and **saves to a pot** (move entries with
  `entries.budget_save = true`, they lower that month's budget via `budgetDeltas`).
- Loan repayments out of Spending can carry `entries.category_id`: `repaidFromBudget` counts
  them as spent in that category (`categoryLines` actual), not a budget change. Not in
  `summary.expenses` (they are repay entries); the report's Actual total adds them.
- **Bills paid into a pot** (1.9.0): move entries with a category and `entries.paid_to_pot = true`
  (`repo.payIntoPot`, Home → Bills to pay → Pay into a pot), from (any account, Spending) to
  (any liquid account, pot). `paidToPots(p)` adds them to the category's actual, like
  `repaidFromBudget`; not in `summary.expenses`, added to the report's Actual total. Excluded from
  `savedAtCloseIn`. Moves with a category are not editable in Quick add (`canEditInQuickAdd`):
  a rewrite would make a plain move and lose the tie.
- `budgetRoom(category, period)` = budget left to check an expense against (Quick add's
  "Over the X budget" step offers Move budget / Record anyway).
- Month close is manual (`closeMonth`): unused budget → linked pots (`categories.savings_fund_id`),
  slot leftovers back, leftover split.
  Those close moves (move entries with a category, `budget_save` not true) don't change the
  budget; `savedAtCloseIn` / `savedAtClose(line)` count them as used (report "Saved" column,
  Spend tab).

- **Misc** (setting `misc_category`): `miscBudget(p)` = plan's `expenseTarget` − other sections, not
  stored; none before `misc_from` (YYYY-MM, set when upgrading). Always the last line.
- Pots: `usePot` = expense with no category (no budget effect, not editable in quick add, left out
  of the report's Actual). `moveToSection` = move with `budget_save` and a category, pot → this
  month; `isFundedFromPot` tells it apart from a save to a pot, `fundedFromPots` raises the budget.

## Words in the UI
- `FundKind.spending` is shown as **This month** and `FundKind.unplanned` as **Floating**; code and
  enums keep the old names. Neither "Spending" nor picking this fund is offered: Quick add asks for
  an account only (`pickAccount`), `pickPot` hides it unless it is already chosen.
- Expense categories are edited only in Monthly plan → Expenses, income types in → Income
  (`showCategoryEditor`, lib/features/setup/category_editor.dart).

## Open month (1.18.0)
- A finished month runs until closed. `ledger.openMonth(today)` = `monthToClose(today)` (oldest
  first) or today's month; `bookDay(today)` = today, or that month's last day. Home, Spend, slots,
  widgets, Can I afford and `FreeToSpend` use them (`bookDayProvider` in widgets); Quick add's own
  date, Entries, Reports, Plan, Save and Income stay on the calendar.
- `_releaseIfDue` passes `bookDay(now)`, so release and "Fill pots on the 1st" run only after the
  close (still dated the 1st). Callers of `releaseDue` / `splitHeldSalary` must do the same. The
  Fill pots reminder waits too. The month snapshot is still taken on the calendar 1st.
- `ledgerProvider` maps through `untilClosed(today)`: release entries dated after the open month
  (made by < 1.18.0) are left out of the view, never deleted.

## Editing pots (1.19.0)
- `showFundEditor` (features/setup/fund_editor.dart), from Accounts & pots and the pot's page.
  `ledger.fundUse(id)` says what keeps a pot: plan (also blocks archiving), history, section.
  `SetupRepository.deleteFund` checks it again in its transaction; only savings pots and goals.

## Month snapshot (1.8.0)
- Setting `month_snapshot_YYYY-MM` = JSON {plan (encoded AllocationPlan), budgets {id: poisha},
  categories {id: {parent, fixed, due, pot, archived}}} for every expense category but slots.
  Taken by `repo.ensureMonthSnapshot(p)` (insert-or-ignore, never replaced): on app start
  (`integrations._snapshotIfDue`, the first open in a month) and before any plan save or category
  add/edit. Months with one read from it: `planFor`, `budgetsFor`, `categoriesIn(p)` (copies
  with the month's parent/fixed/due/pot; names live), `archivedIn` (absent from snapshot = added
  later: counts only with actual). Months without one (before 1.8.0) read live values.
- `ledger.categories` stays live: quick add, editors and the plan screen (next month) use it.
  Pickers that change a running month's budget (Move budget, slots, Save to pot) list
  `budgetCategoriesIn(p)` (month view), not `leafCategories` (live). `leafCategories(kind,
  month:)` (Quick add, loan repay, buy from goal) = live leaves ∪ `budgetCategoriesIn(month)`:
  new categories at once, archived/split ones until the month ends (1.9.1).
  Anything month-specific (categoryLines, budgetRoom, Misc, unused budget at close) goes
  through `categoriesIn(p)`. Slots, budget moves and saves to pots still change a running month.

## Monthly plan (lib/ledger/allocation.dart)
- `AllocationPlan` JSON in settings. Dated: base key `allocation_plan`, changes from a month in
  `allocation_plan@YYYY-MM`. Always read with `ledger.planFor(period)` (or `latestPlan`).
- The plan is a **blueprint** used when income arrives (`latestPlan`). `receiveIncome`:
  pots filled at once (moves "Salary plan"), spending part → Spending or the nextMonth fund
  (parked, `IncomeTo.nextMonth`), the rest → the **Floating** fund (`FundKind.unplanned`, not
  monthly). Release on the 1st only moves parked money; it splits only when
  split_on_release_<month> == 'true' (old data). 'done' = split handled.
  `splitHeldSalary` (run on app start) splits a salary parked whole by versions ≤ 1.4.3, for this
  month or last month if not released yet. Editing an income never splits again.
  1.10.0: the key constants live in ledger.dart (`splitOnReleaseKey`, `splitDone`, `splitOnFirst`).
  Parking the main income with the split off sets `on_first` ("Fill pots on the 1st") or `done` +
  `pots_filled_<month>`=skipped; other incomes never touch the key. `LedgerRepository.splitDue`
  decides when the catch-up runs (`on_first` only once the 1st has come, with `planFor` that month,
  moves dated the 1st). `releaseDue` subtracts every outflow from the held pot since the 1st.
  `ledger.potsToFill(today)`: the month's salary (parked last month or received this month) has
  no `salaryPlanNote` move since it arrived and no `pots_filled_<month>` → Needs attention
  "Fill your pots as planned" → `repo.fillPots` (applyAllocation from This month) / `skipFillPots`.
- `matchBalance` (1.10.1): a positive difference on (account, This month) goes to (account,
  Floating); negative stays on the pot given. Home breakdown "Not in any budget" = `summary.unplanned`,
  To Floating = moves from This month per account, biggest first, note 'Not in any budget'.
- `ledger.spentByFund(p)`: expense postings by fund (Home "Spent in <month>"); refunds count.
  Plan screen saves to `allocation_plan@<next month>`; its budgets apply from next month.
- Refund = an expense entry with a **negative** amount (`repo.refund`), same category/tracker.

## Settings keys (table `settings`)
allocation_plan(@YYYY-MM), tax_rules, tax_inputs_<year>, income_tax_types, zakat_inputs,
borrow_charge_bp, month_leftover, app_lock, insights_off, home_collapsed, sms_on, sms_since,
sms_handled, sms_senders, last_backup_at, last_auto_backup_at, auto_backup_off,
split_on_release_<YYYY-MM> (true/done/on_first), pots_filled_<YYYY-MM> (done/skipped), month_snapshot_<YYYY-MM>, archived_from_<categoryId> (YYYY-MM: an archived category still
counts before that month, `ledger.archivedIn`; missing = archived before 1.7.1, hidden always), theme_mode, theme_palette, theme_pure_black.

## Cloud sync (1.11.0; lib/data/cloud_sync.dart, cloud_config.dart, s3_storage.dart, lib/app/cloud.dart)
Replaced the 1.7.0 Google Drive backup (removed; old `drive_backup_*` setting rows are left, unused).
Same approach as the owner's Ledger app (~/Projects/ledger, CloudSync.cs / S3Storage.cs):
direct Postgres over the Supabase **Session pooler** URI + Supabase Storage via its S3 endpoint.
- **One-way mirror, phone is the truth.** Rows are mutable with autoincrement ids and hard
  deletes, so no merge: each sync makes the cloud rows equal the phone's. Rows = `Backup.rows(db)`
  (same JSON as a .mft). Postgres schema `myfin` (RLS on, no policies → not on the REST API):
  `books(book pk, schema_version, device, synced_at, counts jsonb)` and
  `rows(book, tbl, pk, hash, data jsonb)`. book = app id (prod and dev separate). pk per table:
  id; month_closes `year-month`; investment_details accountId; settings key. hash = sha1 of
  the row's jsonEncode; sync sends rows whose hash differs (400 per statement via
  `jsonb_array_elements`) and deletes keys the phone no longer has, in one transaction.
- **Hand-off (1.12.0).** `cloud_synced.json` = hashes of the shared rows at this device's last
  sync. Cloud `synced_at` ≠ this device's `lastSyncAt` (someone else wrote) → if local hashes ==
  synced hashes (no own changes), or never synced and 0 entries: `_pull` = open the live copy,
  `beforeReplace` (AutoBackup.run), `Backup.restore` keeping this device's own settings →
  `SyncOutcome.pulled` (snackbar from `AppIntegrations._onCloud`, counted by `CloudStatus.pulls`);
  else `blockedOtherPhone` → "Use the cloud copy" (`pullNow`) / "Use this device's data"
  (`force`). Own lastSyncAt == cloud → push. 0 entries but cloud has some → `blockedEmpty`.
  Cloud schema_version > app's → never written. After a manual restore `adoptCloudCopy()` + sync.
- A sync writes the cloud only when rows differ (or no book / schema changed): re-stamping
  `synced_at` after a mere load would make two open devices load each other forever.
- `CloudSync.deviceSettings` (theme_*, app_lock, sms_*, home_collapsed, last_backup_at,
  last_auto_backup_at, auto_backup_off) never go to the cloud; a pull keeps the device's own.
  `books.device_name` ("Phone", "Windows PC (HOST)") names the writer in messages.
- Restoring photos merges: files already on the device stay, downloads add the rest (without
  storage a restore used to empty the receipts folder).
- **When:** only while open (owner's rule). `AppIntegrations`: load + sync on first ledger,
  `changed()` on every later ledger emission (4 s debounce), sync on resume and every 2 minutes
  while in front (`CloudSyncController.every`), timers cancelled on pause.
  No WorkManager/background.
- **Storage** (optional): bucket `myfin-files` (private, created if missing). Receipts at
  `<book>/receipts/<name>` (uploaded once, never deleted: older backups may need them);
  weekly `.mft` without photos at `<book>/backups/`, newest 8 kept. Restore downloads the
  referenced receipts. Own SigV4 signer (tested against the AWS doc vectors).
- **Secrets/state off the DB:** app support dir `cloud.json` (URI, S3 keys), `cloud_state.json`
  (last synced_at, last cloud backup, counts), `device_id` (random per install). Writing sync
  state to the settings table would itself be a change to sync, and would put secrets in backups.
- TLS is `SslMode.require` (encrypted, certificate not verified, as Npgsql Require in Ledger).
  Pinning Supabase's root CA (`verifyFull` + SecurityContext) is a possible hardening.

## Desktop (1.13.0; lib/desktop/, lib/core/device.dart, windows/, linux/)
- Same project, two UIs. `isDesktopLayout` (from `defaultTargetPlatform`, so tests choose it with
  `debugDefaultTargetPlatformOverride`) picks `DesktopShell` + `DesktopHome` in the router; Spend,
  Save, More and everything `openScreen` opens are the phone screens in `DesktopPage` (max width).
  Sheets get `maxWidth: 560` via the theme (`main.dart _forDevice`). Owner's design: canvas
  https://claude.ai/artifact/VsPj6gEzctaYQkJw88XY35 page "Combined".
- `isDesktopPlatform` / `isAndroid` / `canLock` (from `Platform`) guard plugins: quick_actions,
  home_widget, SMS are Android only; app lock on Android + Windows (Hello), never on Linux.
- Desktop data in `desktopDataDir()` = app support dir (`%APPDATA%\My Fin Tracker\My Fin Tracker`,
  `~/.local/share/com.myfin.my_fin_tracker`), debug builds in its `dev/` subfolder: database,
  receipts, cloud files, auto backups. Android paths unchanged (real data). Cloud book on desktop:
  release → production book, debug → dev book (`desktopBook()`).
- Pages (1.15.0, owner's feedback "pages mostly white space"): `DesktopSpend`, `DesktopSave`,
  `DesktopLoans` (Loans is its own tab on PC), `DesktopMore` (no example data / delete all:
  with sync they would replace real data everywhere), `IncomeScreen(embedded)`; router branches
  `/`, `/spend`, `/save`, `/more`, `/loans`, `/income` (phone uses the first four); rail order
  Home, Spend, Income, Save, Loans, More. Shared: `DeskPage`, `DeskHeader`, `DeskStats`/`DeskStat`.
- Home "What your money is for": this month's income from `planFor(period)` (plannedIncome,
  else summary.monthIncome) split into Monthly budget (summary.budget), each plan item's pot,
  the rest To Floating; under it all money now by fund. `_StackBar` rows must stretch (an empty
  ColoredBox has no height: the 1.13 bar drew nothing).
- `QuickAddSheet(embedded: true)`: the Home panel; no keypad, keys type the amount (also in the
  sheet), Enter saves, cleared after save instead of popping.
- Icons from the phone's vector by `tool/make_desktop_icons.py` (Pillow): Windows .ico, Linux
  `linux/runner/app_icon.png` (installed to bundle `data/`, set in `my_application.cc`).
- Window: 1440×900 default, min 1024×680 (Windows `WM_GETMINMAXINFO`, Linux size request).

## In-app update (1.14.0; lib/data/updater.dart, lib/app/update.dart, update_ui.dart, .github/)
- Same as Ledger. A `v*` tag runs `.github/workflows/release.yml`: tag must equal pubspec
  version → tests → Android (release key → `android`; the dev app is not released),
  Windows zip (windows-latest), Linux tar.gz → `.github/release-upload.sh` puts them in private
  bucket `myfin-releases/<version>/` with 1-year signed links and upserts `myfin.releases`
  (version, notes, files jsonb [{platform,name,url,sha256,size}]) → GitHub release (history).
  Missing key → that app skipped; missing Supabase secrets → no in-app update, GitHub release only.
- Apps read `myfin.releases` through the existing Postgres connection (`CloudDatabase.releases`,
  42P01 = none yet) at cloud start and hourly (`UpdateController`); no cloud → no updates.
  `updatePlatform` picks the file (the dev app asks for android-dev, which no release has, so it
  is never offered an update). Update now: AutoBackup.run +
  syncNow → `downloadRelease` (size + SHA-256, deleted if wrong) → install: Android method
  channel `myfin/update` (FileProvider `${applicationId}.updates`, cache/updates,
  REQUEST_INSTALL_PACKAGES; first time opens "install unknown apps" and asks to tap again);
  Linux `unpackRelease` to `<dir>.new` + `swapFolders` (old kept as `<dir>.old`) + restart;
  Windows a `.cmd` (`windowsSwapScript`) waits for the PID, swaps, restarts (files are locked
  while running). Debug builds and unwritable folders can't self-update (`cannotInstall`).
- UI: desktop `UpdateRailItem` (top of rail) + `UpdateRow` in Settings; phone snackbar once per
  version (`AppIntegrations._onUpdate`) + `UpdateRow` in More → About. Not mandatory (Ledger's is).

## Income (1.15.0; lib/ledger/income.dart, lib/features/income/)
- `IncomeReport.of(ledger, IncomeYear, today)`: income entries (type income) per month July–June
  and per category, this year to today (a past year to 30 June) vs last year to the same day
  and in full. Other money in apart: collect, borrow from people (loan kind borrowed), refunds
  (negative expenses). Cash basis: an income counts on the day it arrived (a salary held for
  next month counts in the month received). One screen; ≥1000 px wide → desktop layout.
  Charts `YearBars`, `TrendLine` in lib/ui/charts.dart.

## Schema history (lib/data/database.dart; fixtures in test/fixtures)
2 investments/purchases/trackers · 3 categories.savings_fund_id · 4 slots + budget_moves ·
5 entries.receipt · 6 entries.budget_save · 7 tracker_amounts · 8 data only: fund names, Misc (`setupFloatingAndMisc`, also run after a restore) ·
9 entries.paid_to_pot (added before the v8 data step in `onUpgrade`).
Backups (`backup.dart`) list every table; older backups restore with missing tables empty.

## Android side
- MainActivity: MethodChannel `myfin/sms` (READ_SMS, read-only inbox).
- Widgets: QuickAddWidget (left to spend), FreeToSpendWidget, MonthGlanceWidget (4×2); data written
  by `lib/app/integrations.dart` via home_widget; URIs `myfin://quickadd[?mode=income]`, `myfin://home`.
- Permissions: INTERNET only for "Get today's price" (Zakat; currency-api, no personal data).
- Icon: adaptive (`drawable/ic_launcher_foreground.xml`, ৳ from HindSiliguri); debug uses orange
  background (`src/debug/res`).
