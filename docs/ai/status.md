# Status (update when it changes)

- Current version: **1.19.1** (schema 9). 1.19.1: PC Home's Day by day chart has a second line, the
  average spent a day so far. Proposed 2027-01-01, waiting for a go: merge entries when two devices
  both changed, instead of choosing one copy. 1.19.0 (owner, 2027-01-01): Edit on a pot's page (name, goal
  target, archive, delete if never used). Discussed, not built: Reopen a closed month (December was
  reopened by hand in Supabase on 2027-01-01). 1.18.0 (owner, 2027-01-01): a new month's money and
  budgets wait until the month before is closed; Home, Spend and widgets stay on the finished month
  (replaces "released on the 1st without closing"). 1.17.0 (owner, 2026-12-30): desktop Save lists pots and goals
  in a table, sortable by any column (third click = own order; the sort is not saved). Phone
  unchanged. 1.16.0 (owner's PC feedback 2026-12-30): desktop Home shows
  Cash drawer and Where your money is under Floating (above Next month); desktop Spend's row menu
  adds an expense from This month (a section with sub-categories asks which; a bill starts on what
  is left to pay). Phone unchanged. 1.15.4: same app; workflow takes the password secret
  under either name and names missing secrets (v1.15.3 skipped the phone app: secrets not found). 1.15.3: same app; first release with the dev app left
  out of the workflow (owner). 1.15.2: the dev app is released as an arm64 profile
  build (~40 MB; the 181 MB debug APK was refused by Supabase's 50 MB limit, failing the whole
  upload); upload skips a refused file instead of failing. After 1.15.2 (owner): the dev app is
  not released at all; CI builds the phone app, Windows, Linux. Phone APK not built in CI on
  v1.15.1: the owner's Android signing secrets are missing or misnamed. 1.15.1: Windows build fix (v1.15.0's Windows job
  failed on MSVC rejecting local_auth_windows' experimental coroutines). 1.15.0 (owner's PC feedback 2026-12-03): desktop
  Spend, Save (charts), Loans (own tab), More rebuilt to fill the screen; Home money bar fixed and
  shows this month's income split (plan); Income screen (fiscal year vs last year) on phone + PC.
  Linux app now builds on this machine (owner installed the tools). Open: sub-screens opened from
  the pages are still the phone's at 960 px.
  1.14.0: in-app update like Ledger (tag → GitHub
  builds all, Supabase `myfin-releases` + `myfin.releases`, apps offer Update now). Needs the
  owner's GitHub secrets; first real test is the release after this one (UAT 36).
  1.13.0: desktop app (Windows, Linux) with its own UI
  (owner's combined design: B + A's rail + C's money board, sync at top, Day by day under the
  money bar, Settings with dark mode, ৳ icon); built on GitHub (desktop.yml), not run on a real PC
  yet.
  1.12.0: hand-off sync between devices (owner chose
  hand-off over merge, 2026-12-02): a device with no own changes loads the newer cloud copy (after
  a local auto backup), both changed → ask; device-only settings never synced. Next (agreed plan):
  1.13.0 desktop app (Windows/Linux, own UI from the canvas https://claude.ai/artifact/VsPj6gEzctaYQkJw88XY35
  page "Combined"), 1.14.0 in-app update + GitHub release workflow on a version tag.
  1.11.0 (owner asked 2026-12-02): Google Drive removed;
  cloud sync to the owner's Supabase (same approach as ~/Projects/ledger), only while the app is
  open; receipts + weekly .mft in Supabase Storage. Kept: Make a backup, Automatic backup,
  Restore. Not tested against a real Supabase project yet (needs the owner's URI/keys): UAT 33.
  1.10.1: owner's rule (2026-12-01): "anything not in a
  budget and not in a pot should be Floating". Match balance surplus in This month → Floating
  (shortfall still from This month); Home budget breakdown shows "Not in any budget" (summary
  `unplanned` > 0) with one-tap To Floating. Not automatic: month-end carry still stays in This
  month unless moved (1.6.0 decision; ask the owner before sweeping it automatically). Owner's
  ৳5 = the 30 Nov statement match. Owner filled December's pots (৳50,902) and moved WPPF ৳9,389
  to Baby And Akika; checked in the 1 Dec 14:34 backup. 1.10.0 (owner's month-end, 2026-12-01): Floating screen →
  Move to a pot; a salary parked with the split off fills its pots on the 1st ("Fill pots on 1 X",
  on by default) and Needs attention offers "Fill your pots as planned" when a month's salary was
  never split (owner's December: salary ৳94,912 + bonus ৳7,990 parked whole by 1.9.1, split marked
  done, pots empty; checked against the 30 Nov production auto backup); Home "Spent in <month>"
  card (expenses by pot). Release now counts any money taken out of the held pot since the 1st
  (the old catch-up on the 1st would have released too much). 1.9.1: archived/split categories stay in Quick add,
  buy-from-goal and loan repay-from-budget until the month ends (owner chose this 2026-11-17,
  replacing 1.7.1's "hidden from quick add at once"). 1.9.0: Bills to pay → Pay into a pot (counts as
  paid, money kept in the pot in any account, e.g. bank money put aside as cash); moves tied to a
  budget are no longer editable in Quick add (an edit turned the owner's Cycle save into a plain
  move, so the bill came back); Move budget / slots / Save to pot list the month's categories from
  its snapshot (Abbu missing after the December plan changed it). 1.8.0: each month runs on a snapshot of the plan,
  budgets and categories taken at its first app open; changes start next month. 1.7.1: archiving a category counts from next month
  (an unpaid bill archived mid-month stays in Bills to pay). 1.7.0: weekly encrypted backup to Google
  Drive. 1.6.1: Tax screen = current year, Projected vs Recorded
  (entries only); last year as a card until 30 Nov. 1.6.0: Owner's model now: money is in sections (This month),
  Floating (not tied to a month), parked (Held for next month) or pots. Salary: pots at once, the
  plan's expense part parked to the 1st, extra to Floating. Month-end leftover: Carried forward
  unless moved to a pot in the close sheet. November's existing carry stays Carried forward.
- Production data: salary recorded as ৳87,646 but ৳94,912 arrived (owner confirmed 2026-10-31:
  bank short by ৳7,266). Fix in the app: edit the salary entry's amount (no second split; Held
  for November then becomes ৳52,000).
- The owner started using the app for real in October 2026 and stopped the Excel sheet.
  Raise from November: salary ~৳1,00,000 arrives 26 Oct, held for November (plan saved "From November").

- Owner's data after 1.9.0: the Cycle move edited to cash (Nov 2026) is a plain move now; the
  owner should delete it and redo it with Pay into a pot (UAT section 29). Not checked against
  the phone's data: it was not connected.

## Waiting for the owner's go
- Asked 2026-11-09, discussed, not started: an AI model in the app (on-device first suggested);
  "next-gen" ideas (forecast to next salary, bill detection, what-if, price tracker, goal
  autopilot, Bangla/voice, family sharing). Nothing chosen yet.
- Supabase for cloud sync: owner to create a project (ideally separate from Ledger's: the
  pooler password opens the whole project) and an S3 access key; enter them in dev first (UAT 33).
- Cloud sync is one-way (phone → cloud) by design. Real two-phone sync would need row ids that
  don't collide, updated_at and tombstones on every table: ask before doing it.
- "Use Floating" in the Over budget step / Move budget / New slot (offered, not asked for yet).
- Move dev data into production (approved "replace everything"; do it via in-app backup/restore
  with the phone unlocked and connected, or from 1.11.0: production → Restore from cloud → the dev copy).

## Known limits
- SMS parser written without real City Bank/bKash samples; tune when messages are reported.
- Tax defaults: Finance Act 2026 as reported (৳4,00,000 general threshold, 10–30% slabs); rebate
  rate uncertain (15% vs 10%); all editable in the app.
