# Conventions

## Code
- Match surrounding style; `dart format -l 100`. Short doc comments on public classes/functions,
  written in plain English for the domain ("Left to spend after bills").
- UI words: "pot", "goal", "Left to spend", "Bills to pay", "Monthly plan", "Move budget",
  "Save to pot", "slot". Amounts via `formatTaka`; use `taka(…)` in tests.
- Sheets: `showModalBottomSheet(useRootNavigator: true, isScrollControlled: true, …)` + `SheetBody`.
- Don't use `ref` in `dispose`; capture what you need in `initState`.
- New settings: add a `const xxxSetting = '...'` next to the code that owns it.
- Glyph trap: IBM Plex has no ✓; use icons. Arrows ↑↓→ are fine.

## Tests
- Unit tests build data with `loadSampleData(db)` on `NativeDatabase.memory()`; sample "today" is
  2026-10-08 (October left to spend ৳24,420, bills ৳4,000, Bank ৳1,23,970, total ৳1,32,920).
- Screen tests: `tester.view.physicalSize = Size(1080, 2340)`, `devicePixelRatio = 1080/384`,
  override `ledgerProvider`, `todayProvider`, and `repositoryProvider` when the screen writes.
- Pitfalls seen before:
  - The sample closes September. A test whose "today" is in November or later stays on October
    until it calls `closeMonth(const Period(2026, 10))` (see architecture.md, Open month).
  - `Label` upper-cases text → find `'NEEDS ATTENTION'`, not `'Needs attention'`.
  - `AmountRow` with `detail` is rich text → `find.textContaining(x, findRichText: true)`.
  - Screens with TextFields have several Scrollables → pass `scrollable: find.byType(Scrollable).first`.
  - Lazy lists: scroll back (`-300`) before tapping things above; `ensureVisible` before `tap`.
  - DB reads/writes inside widget tests need `tester.runAsync`.
  - Dropdowns in sheets need `isExpanded: true`, or the test font overflows them.
  - Code that changes the plan or a category must call `repo.ensureMonthSnapshot` first (see architecture.md).
  - Riverpod `FutureProvider`s first read in the test zone never complete inside `runAsync`
    (cloud sync hung). Start the call in the test zone and let real I/O run in short
    `runAsync` delays between `pump`s: see `run()` in `test/ui/backup_screen_test.dart`.
  - Two screens on the stack (setup over Backup & restore): scope the scrollable with
    `find.descendant(of: find.byType(TheScreen), matching: find.byType(Scrollable)).first`.
  - Desktop screens: set `debugDefaultTargetPlatformOverride = TargetPlatform.windows` in the
    test and back to null before it ends; 1440×900 at DPR 1. `Platform.*` is still Linux there,
    so `canLock` is false (expect the Linux text). Find Quick add's chips inside
    `find.byType(QuickAddSheet)`: the same category names appear in the This month column.
  - `IncomeYear` has no `==`: compare `startYear` (a `year == current` check silently failed).
  - `DeskCard` is a `Material` (not a coloured `Container`): ListTiles inside need it.
  - Cloud tests use `test/data/cloud_fakes.dart` (Postgres + Storage in memory); never a real project.
  - `drift` exports `isNull/isNotNull` → `import 'package:drift/drift.dart' hide isNull, isNotNull;`
- Upgrade tests: create old schema from `test/fixtures/schema_vN.sql`, set `PRAGMA user_version`,
  open, check data and `old.schemaVersion`.
