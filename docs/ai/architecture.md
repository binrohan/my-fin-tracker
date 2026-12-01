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

## Google Drive backup (lib/data/drive_backup.dart, lib/app/google_drive.dart)
- Weekly, after the local auto backup (`integrations._driveBackup`), when `drive_backup_on` and
  `drive_backup_last` is 7+ days old. Errors go to `drive_backup_error` (shown on the card).
- File = `MFTE1` | salt 16 | nonce 12 | mac 16 | AES-256-GCM(.mft). Key = PBKDF2-SHA256,
  120k rounds, from the password; kept in app support dir `drive_key.json`, never in the DB
  (so never inside a backup). The password is not stored.
- Auth: `google_sign_in` 7 authorization only (no `authenticate`, so no web client id needed),
  scope `drive.appdata`; REST over dart:io `HttpClient`. Files live in `appDataFolder`.
- Google Cloud needs Android OAuth clients for both package names with their SHA-1s.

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
