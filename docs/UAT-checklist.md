# My Fin Tracker: UAT checklist

Test on your phone in **My Fin Tracker** (the real app, not "My Fin (dev)").
Tick each line when it works. If something is wrong, note it under **Issues** at the end:
what you did, what you expected, what happened, and a screenshot if you can.

Tip: do sections 1–3 on day one, then use the app normally for a few weeks and do the rest as each situation comes up.

---

## 1. Start

- [ ] More → **Delete all data** works (the app may have example data from testing).
- [ ] More → **Starting balances**: enter your real Bank, Cash and bKash amounts, split into Spending and Monthly Savings. Save.
- [ ] Home shows the total you entered under **Where it is**, and the same total under **What it's for**.
- [ ] Home shows **✓ Balanced**.
- [ ] More → **Accounts & pots**: rename or add accounts (another bank, Nagad) and add your real goals with target and date.
- [ ] More → **Monthly plan → Expenses**: add sections, tap a name to rename, archive or set the due day on fixed bills.
- [ ] More → **Budgets**: enter your monthly budget per category. The total at the bottom is what you expect.
- [ ] More → **Salary plan**: enter what you set aside each month (savings, goals, DPS).

## 2. Every day

- [ ] **+** → type an amount → tap a category → **Save**. It takes three taps.
- [ ] Left to spend on Home goes down by exactly that amount.
- [ ] The category you use most moves to the front of the chips after a few entries.
- [ ] **Paid from** remembers the last account you used.
- [ ] Add an expense with a **note**, and one on an **earlier date**.
- [ ] Add **income**: after Salary, the snackbar offers **Set aside ৳…**. Tapping it moves the money as your plan says.
- [ ] **Move**: Bank → Cash withdrawal. The total doesn't change; Bank goes down and Cash goes up.
- [ ] Spend → **See all** → tap an entry → **Edit** the amount → every total updates.
- [ ] **Delete** an entry → it's gone everywhere.
- [ ] Long-press the app icon → **Add expense** opens quick add.
- [ ] Add the **widget** to your home screen (long-press the home screen → Widgets → My Fin Tracker). It shows Left to spend; **+** opens quick add.

## 3. Backup (do this before trusting it)

- [ ] More → Backup & restore → **Save backup to phone** → choose Downloads. The `.mft` file is there.
- [ ] **Share backup** to Telegram or email (to yourself).
- [ ] **Automatic backup** shows "Last: …" after you reopen the app.
- [ ] **Restore test:** make a backup → add a test expense → **Restore from file** → the test expense is gone and everything else is as before.

## 4. Spending and bills

- [ ] Spend tab: each category shows actual against budget. Sub-categories (Fixed) open and close.
- [ ] Fixed bills show **paid** or **due on the …**.
- [ ] **Pay N remaining fixed bills** pays them in one step.
- [ ] Going over a budget turns that category red.
- [ ] **Last 6 months** chart appears from the second month on.

## 5. Savings, goals and loans

- [ ] Save tab → tap Monthly Savings → **Deposit** and **Withdraw** work and show in History.
- [ ] A goal shows % done, the monthly amount needed, and **On track** or **Behind**.
- [ ] **Borrow** from savings: the charge (5% by default) is added; Home shows the borrowed amount.
- [ ] **Pay back** part, then the rest. The loan shows as paid and savings get the charge.
- [ ] **New loan → Lend** to a person (new name). Save tab shows "lent out"; net worth is unchanged.
- [ ] **Money received back** from that person.
- [ ] **New loan → Borrow** from a person, then **Pay back**.
- [ ] Goal **Buy it**: records the purchase, the goal shows **Achieved**, and the item appears in **Buying**.

## 6. Cash drawer

- [ ] Home → **Cash drawer** shows cash split by sector.
- [ ] **Count cash** note by note: when it matches, it says so; when it doesn't, the difference is recorded.
- [ ] **Move between sectors** changes the split, not the total.

## 7. Investments, buying, trackers

- [ ] More → Investments → **Add investment** (your DPS or FDR with its current value). Net worth goes up by that value.
- [ ] **Pay instalment** moves money from the bank and the instalment count goes up.
- [ ] **Update value** shows the growth.
- [ ] Quick add → **Major purchase** chip → the item appears in More → **Buying** with its amount.
- [ ] Edit a purchase: add the shop and warranty date.
- [ ] More → Trackers → new **Countdown** (budget and end date). Tag an expense to it in quick add; "left" goes down.
- [ ] New **Project**: tag expenses; "spent so far" adds up.

## 8. Month end

- [ ] On the 1st, Home shows **"<last month> is over"**.
- [ ] **Close**: enter the bank statement balance; if it differs, the difference is recorded.
- [ ] Choose **carry forward** (or move to savings) → the new month starts with that leftover.
- [ ] **View report** opens last month's PDF.
- [ ] More → **Match balance** with your bank app at any time.

## 9. Reports

- [ ] More → Reports & export → a month → the PDF figures match the app.
- [ ] **Share**, **Print** and **Save to phone** work.
- [ ] The **annual report** shows the year so far.
- [ ] **Export for Excel**: open the CSV in Excel. Dates, amounts and Bangla text look right.

## 10. Reminders

- [ ] Home **Needs attention** lists a bill due in the next 3 days.
- [ ] It shows **No backup yet** / **Last backup N days ago** after 7 days without a backup.
- [ ] Tapping a reminder opens the right screen.

## 11. Appearance and security

- [ ] More → Appearance: **System / Light / Dark** switch straight away.
- [ ] **Ocean blue** and **Plum** change the colours everywhere; **Ledger green** brings it back.
- [ ] **Pitch black** in dark mode: the background is fully black.
- [ ] More → **App lock** on → close the app for 1+ minute → reopen → it asks for your fingerprint or PIN.
- [ ] With the app lock on, the widget shows **Locked** instead of the amount.
- [ ] About shows the version.

## 12. Moving to a new phone (optional, any time)

- [ ] Install the app on the other phone → Backup & restore → **Restore from file** → all data is there.

## 13. New in 1.0.7

**Compare with last month**
- [ ] Expenses tab: categories that changed a lot show **↑ 25% vs Sep** (orange) or **↓** (green) under their bar.
- [ ] The **Compared with September** card says which days it compares (e.g. 1–14 Oct against 1–14 Sep) and lists what you spend more and less on.
- [ ] The monthly PDF has a **Compared with …** table.
- [ ] More → Rules → **Compare with last month** off hides all of it.

**Receipt photos**
- [ ] Quick add, expense: the camera icon in the note field → **Take a photo** → save. The entry shows a small receipt icon in All entries.
- [ ] Open the entry: the photo shows; tap it to zoom; **Replace** and **Remove** work.
- [ ] Back up, then look at the backup size: it includes the photos. (Restore on another phone shows them.)

**Bank messages (SMS)**
- [ ] More → Rules → **Suggest entries from SMS** → allow SMS access.
- [ ] After a bKash payment or a City Bank debit, Home → Needs attention shows **1 bank message to add**.
- [ ] **Add** opens Quick add with the amount, date, account and shop filled in. After saving it disappears from the list.
- [ ] **Dismiss** removes a message for good.
- [ ] A cash out / ATM withdrawal is offered as a move to Cash.
- [ ] **Senders**: check bKash and City Bank point at the right accounts. If a message is missed or read wrongly, copy it into Issues below (hide account numbers).

**Tools (More → Tools)**
- [ ] **Can I afford it?**: type a price; the answer changes from **Yes** to **tight**, **from savings**, **Not now** as the price grows. **Save up for it as a goal** creates the goal.
- [ ] **Zakat**: bank, investments and loans are filled in from the app; type over one, the ↺ button brings the app's figure back. Enter silver price a gram → the nisab and the zakat appear.
- [ ] **Income tax**: salary comes from your entries + plan; the steps add up. The ⚙ button edits slabs and rates; Save keeps them.

## 14. New in 1.0.8

- [ ] Zakat → **Get today's price** fills both prices a gram and shows the date. With no internet it shows a message instead.
- [ ] Zakat → **Next zakat date**: pick a date. **On <date>, in N days** shows the expected net and zakat.
- [ ] Pick a date that has already passed: the same date next year is used.
- [ ] Type a different **Wealth grows each month by**: the expected zakat changes. ↺ brings back the app's figure.
- [ ] Income tax: **Projected** and **Recorded** both show; switching changes the steps.

## 15. New in 1.0.9

- [ ] Spend → **New slot**: set **Likely to spend on** to a day 2 days from now → create. The slot card shows the date, and the category list shows **slot · <day> <month>**.
- [ ] Home → Needs attention shows **<slot> in 2 days** with the amount set aside. Tapping it opens Spend.
- [ ] Spend all of the slot's money: the reminder goes away.
- [ ] An older slot without a date: **Set date** adds one; **Change date** moves it.

## 16. New in 1.1.0

**Save to a pot during the month**
- [ ] Link Rice Bag to the Rice Bag pot (Monthly plan → Expenses → tap Rice Bag → Unused budget goes to).
- [ ] Spend → tap **Rice Bag** (or **Save to pot**): the pot and the unspent amount are filled in. Save.
- [ ] Rice Bag shows **saved ৳1,000**; the pot grows by ৳1,000; Left to spend and Budgeted both drop by ৳1,000, and nothing becomes **Short**.
- [ ] If Rice Bag is a fixed bill, it's no longer "due" on Home or in Pay remaining bills.
- [ ] **Undo** (Slots & budget moves card) puts it all back.

**Home**
- [ ] Tap **This month**, **Where it is**, **What it's for** and **Needs attention** headings: each folds and shows a total or count. Close and reopen the app: they stay folded.
- [ ] More → Appearance → Home page → **After bills**: the main card shows **Free to spend** = Left to spend − Bills still to pay, with the sum. **Bills to pay** lists unpaid bills; **Pay all** works.
- [ ] Switch back to **Standard**.

## 17. New in 1.1.1

- [ ] Income tax → Salary note reads like "Recorded ৳… + estimated ৳… for 3 months before your entries + plan ৳… for 8 months to come". July–September (before the app) are included.
- [ ] **Projected** includes the estimated earlier months; **Recorded** does not.
- [ ] **Which incomes are taxable**: set Bonus to **Not taxable** → it leaves Other taxable income. Set it back.
- [ ] Monthly plan → Income → Income types → tap one: **For income tax** shows the same choice.

## 18. New in 1.2.0

**Raise from next month**
- [ ] More → Monthly plan → change the salary, split and budgets → **Save** → *When should this apply?* → **From November** (already chosen if the salary is "for next month") → Save. The message says October stays as it was.
- [ ] Open the plan again: October's figures, and a yellow **Changes from November** note (Salary ৳85,000 → ৳1,00,000, …). **View / edit** shows November's plan with a bar "October keeps its plan"; **Back to October** returns.
- [ ] Spend tab (October): budgets and Short/Unplanned unchanged.
- [ ] Income tax: July–October at the old salary, November–June at the new one.
- [ ] On 26 Oct the reminder and the Record sheet expect the **new** salary (it is November's money).
- [ ] After 26 Oct salary (For November) → on 1 Nov the release uses the **new split**.
- [ ] **Cancel** on the yellow note brings November back to October's plan.

**Tracker: Add amount**
- [ ] More → Trackers → a tracker → **Add amount** (e.g. ৳3,000, "Paid by Abbu") → it shows under **Outside your accounts** and in the total.
- [ ] Left to spend, balances and the monthly report don't change.
- [ ] Tap it to edit or delete.

## 19. New in 1.3.0: widgets

- [ ] Long-press the home screen → Widgets → My Fin: three widgets are listed: **Left to spend**, **Free to spend**, **Month at a glance**.
- [ ] **Left to spend** works as before.
- [ ] **Free to spend** shows Left to spend minus bills still to pay, with "≈ ৳… a day · after ৳… bills". Same figure as the After bills Home.
- [ ] **Month at a glance** (4×2): month and day, free to spend, the budget bar, "Spent ৳… of ৳…", "Next: … · date · amount".
- [ ] **+ Expense** opens Quick add on Expense; **+ Income** opens it on Income; tapping elsewhere opens the app.
- [ ] Add an expense in the app: all widgets update.
- [ ] App lock on: widgets show **Locked**.

## 20. New in 1.4.0: one Home, and keeping to the budget

- [ ] Home order: **Left to spend this month** → Needs attention → **Bills to pay** → **Recent** → **Where your money is** → **What your money is for**. More → Appearance no longer has a Home page choice.
- [ ] Main card: big **Left to spend after bills**, ≈ a day; tiles **Left to spend** and **Bills to pay**; chips for where the spending money sits (Bank · Cash · bKash).
- [ ] **What your money is for** is short: Spending, Monthly Savings, Saved for things, Carried forward, Unplanned/Short. Tap → every pot, the Bank/Cash table, This month, Net worth.
- [ ] **Budget by category** opens each budget's "left of"; an over category shows **Cover** → Move budget with it filled in.
- [ ] **Recent**: last five entries; tap one for details; **See all** opens All entries.
- [ ] **What your money is for**: short list; tap → every pot, This month, Net worth.
- [ ] Quick add an expense bigger than its category's budget left → **Over the … budget** → **Move ৳…** → pick From → Move → the expense is saved and the category isn't over.
- [ ] Same again → **Record anyway** saves it over budget; **Cancel** goes back to Quick add.

## 21. New in 1.5.0: salary splits when it arrives

- [ ] After updating, open the app: a held salary from before is split once ("Salary split as planned: … to your pots, … to Unplanned"). Pots (Tax, Korbani, Zakat, Monthly Savings) go up; **Held for November** shows only the spending part.
- [ ] Record a salary: the sheet lists each pot, the spending part (Held for November / Spending now) and Unplanned. After saving, pots are filled at once.
- [ ] On 1 Nov: only the held part becomes November's spending money; pots don't change again.
- [ ] Record a bonus: **Goes to** a pot / Unplanned / Spending now / Held for November.
- [ ] Monthly plan: change the salary → Save: no question, no money moves. Budget edits show "Applies from November".
- [ ] Home: **Unplanned** is the pot; overspending shows as an **Over ৳…** chip on the main card, not in Unplanned. Carried forward is in the details screen only.
- [ ] Open an expense → **Refund (money back)** → ৳1,400 of ৳1,600 → the category's spending drops by ৳1,400 that month.

## 22. New in 1.5.2: saved budgets in the report

- [ ] Reports → Monthly report for October: fixed items whose unused budget went to their pots at close show it under **Saved**, and their **Diff** is 0, not green "unused".
- [ ] Spend tab, October: those items don't offer to save to the pot a second time.

## 23. New in 1.5.3: repayments count as spent; pay a bill from Home

- [ ] Loans → a loan → **Pay back** ৳250 → **Paid from the budget of** Random. Random's budget stays the same; its spent goes up by ৳250. Left to spend goes down by ৳250.
- [ ] Delete that repayment: Random's spent goes back down.
- [ ] Home → **Bills to pay** → tap a bill: Quick add opens with the bill and its amount filled in → Save. The bill leaves the list.
- [ ] Tap a bill linked to a pot (Rice Bag): choose **Pay ৳…** (Quick add) or **Save to Rice Bag Pot**.

## 24. New in 1.6.0: Floating, Misc, one place for sections

- [ ] After updating: balances and pot totals are the same as before. **Spending** now reads **This month**, **Unplanned** reads **Floating**; October's report is unchanged.
- [ ] More has no **Categories**. Monthly plan → **Expenses**: tap a name → rename, fixed bill, due day, pot link, archive. Archived ones are listed at the bottom and can be restored.
- [ ] Monthly plan → **Income** → **Income types**: tap one to edit its tax type; **New income type** works.
- [ ] Monthly plan → Expenses: **Misc** shows monthly expenses minus the sections, and changes as you type. It appears last on the Spend tab and in quick add.
- [ ] **+** Expense: **Paid from** lists only Bank, Cash, bKash. Save stays off until you pick a section.
- [ ] **+** Income: no "For next month" chip. A type not in the plan goes to **Floating**; Salary is split as planned.
- [ ] **+** Move: From and To list only Bank, Cash, bKash.
- [ ] Save tab → **Floating** shows when it has money → **Use money** and **Move to a section**.
- [ ] A pot → **Use money** ৳100 with a note: pot and account drop by ৳100; Left to spend and budgets don't change. It's listed in All entries.
- [ ] A pot → **Move to a section** ৳100 → Random: Random's budget and Left to spend rise by ৳100; next month's Random doesn't. **Undo** on the Spend tab puts it back.
- [ ] Close a month: leftover can go to any pot; the rest is **Carried forward**.
- [ ] A monthly report with a pot used directly: "Not included: ৳… used directly from pots".

## 25. New in 1.6.1: income tax for this year first

- [ ] Tools → Income tax opens on 2026-27 with no year tabs. The top card shows **Projected** and **Recorded**.
- [ ] **Recorded** counts only income entries (Oct onward); it is lower than Projected. Typed figures don't change it. No descriptions under the two figures.
- [ ] Switch to **Recorded**: the working below changes to match.
- [ ] At the bottom, **Last year, 2025-26 · Return due Nov 30, 2026** opens that year on its own screen. From 1 December the card is gone.

## 26. New in 1.7.0: backup to Google Drive (removed in 1.11.0; skip)

Needs the Google Cloud setup done first (see docs/ai/status.md).
- [ ] More → Backup & restore → **Google Drive** → **Connect Google Drive**: the password must be 8+ characters and typed the same twice.
- [ ] Choose your Google account and allow access. The card says **On** with today's time; a snack says it backed up.
- [ ] drive.google.com → Settings → **Manage apps**: My Fin Tracker is listed with hidden app data (the files themselves are not visible; that's expected).
- [ ] **Back up to Drive now** adds one; after more than 8, the oldest go.
- [ ] **Restore from Drive** in the **dev** app (same Google account): pick a backup → a wrong password says so → the right one shows the restore question. Cancel unless you mean it.
- [ ] A week later, opening the app uploads by itself (the time on the card changes).
- [ ] **Turn off**: the card goes back to Connect; Restore from Drive still works with the password.

---

## 27. New in 1.7.1: archiving waits for next month

- [ ] Fix the House Rent move made on 10 Nov (archived before 1.7.1, so it's hidden in November): Monthly plan → Expenses → archived **House Rent** (under Fixed) → turn **Archived** off → Save → open it again → turn **Archived** on (the line says "stop from December") → Save.
- [ ] Home: **Bills to pay** shows House Rent ৳12,500 again; Left to spend after bills drops by ৳12,500 (৳15,370 → ৳2,870 on the 10 Nov backup). Left to spend itself doesn't change.
- [ ] Tap House Rent in Bills to pay → Quick add opens filled in under the old House Rent; after paying, it shows as paid.
- [ ] Quick add's category list doesn't offer the archived House Rent.
- [ ] Monthly plan → Expenses (December) shows only the new House Rent section.

---

## 28. New in 1.8.0: each month runs on a snapshot

- [ ] Before installing: House Rent (under Fixed) was re-archived on 1.7.1, and Bills to pay shows it (section 27). Otherwise November keeps it hidden.
- [ ] First open after the update: nothing on Home, Spend or Bills to pay changes.
- [ ] Monthly plan → Expenses → **Electricity** → turn **Fixed bill** off → Save: Home still lists Electricity in Bills to pay until it's paid this month. Turn it back on afterwards.
- [ ] Add a section **Test**, give it a budget, Save the plan: November's Spend tab doesn't show it and the totals don't change. Archive it afterwards.
- [ ] Change a budget in the plan and Save: November's budget for it stays; the plan shows the new one (December).
- [ ] The note at the top of Monthly plan says changes apply from December and November keeps the plan it began with.
- [ ] Move budget and slots on the Spend tab still change November straight away.

## 29. New in 1.9.0: pay a bill into a pot; Move budget lists this month's categories

- [ ] Before installing (dev): note Bills to pay, and find the earlier Cycle move in Entries (the one edited from bank to cash).
- [ ] After installing: nothing on Home, Spend or Bills to pay changes; row counts match.
- [ ] Entries → that Cycle move: there's no **Edit**, only Delete, with a note that it's tied to a budget (only if it still has the Cycle category; a plain move can still be edited).
- [ ] Delete the earlier Cycle move. Home → Bills to pay → **Cycle** → **Pay into Cycle parked** → From: Bank, Kept in: **Cash** → Pay. Cycle leaves Bills to pay; Spend shows Cycle spent in full; *Cycle parked* has the money in Cash; Left to spend after bills doesn't change.
- [ ] Spend → **Move budget** → From: **Abbu** is in the list for November (even after the December plan changed it), with its budget left.
- [ ] Tap another bill → **Pay** still opens Quick add filled in.

## 30. New in 1.9.1: archived categories stay in Quick add until the month ends

- [ ] Quick add → Expense: the old **Abbu** (archived from December) is still offered in November, and the new **Cycle** is offered too.
- [ ] Loans → repay from this month's money → "counts as spent from" lists the old Abbu while it has budget left.
- [ ] On 1 December, the archived ones are gone from Quick add.

---

## 31. New in 1.10.0: Floating to a pot; pots on the 1st; Spent this month

- [ ] Before installing (production): nothing to note; the 30 Nov backup is on the phone.
- [ ] After installing and opening: December's held money (৳1,02,902) is in This month, as before.
- [ ] Home → Needs attention → **Fill your pots as planned** (December plan: ৳50,902 to 5 pots). Tap it: Monthly Savings ৳40,000, Baby And Akika ৳7,990, Tax ৳1,000, Zakat ৳1,000, Korbani ৳912; Left in This month about ৳53,000. Tap **Fill pots ৳50,902**: the pots go up, This month goes down, the reminder goes away.
- [ ] Savings → **Floating** → **Move to a pot**: pick a pot under To, amount ৳9,389 (or part of it) → Move. Floating goes down, the pot goes up; total money unchanged.
- [ ] Home → **Spent in December**: total; *From This month*, and a line for each pot spent from directly; "November: ৳… in all" below.
- [ ] Late December (salary for January): Record Salary → turn **Split as planned, now** off with *Held for January* → **Fill pots on 1 January** shows on, with the pots' total. Record. Nothing goes to pots yet; Home has no fill-pots reminder.
- [ ] On 1 January, open the app: a message "Salary split as planned: ৳… to your pots", then "January 2027: ৳… income released". Pots filled, dated 1 January.

## 32. New in 1.10.1: money not in a budget or pot goes to Floating

- [ ] Home → **Budget by category**: last line **Not in any budget ৳5** (the 30 Nov bank match). Tap **To Floating**: the line goes away, Left to spend ৳52,000, Floating ৳5.
- [ ] Save → Floating → **Move to a pot** → ৳5 to a pot of your choice.
- [ ] Next Match balance with *more* in the bank than the app: the difference shows in Floating, not This month. With less: This month goes down, as before.

## 33. New in 1.11.0: cloud sync to Supabase (Google Drive removed)

Needs a Supabase project of its own (see the manual, section 15). Test in the **dev** app first.
- [ ] Backup & restore: no Google Drive card. **Make a backup**, **Automatic backup** and **Restore from file** work as before.
- [ ] **Cloud (Supabase)** → **Connect Supabase**: paste the Session pooler URI with `[YOUR-PASSWORD]` still in it → it says to put the password in; with the real password the button works. Endpoint and region fill in by themselves.
- [ ] Add the Storage access key ID and secret → **Connect and sync**: "Connected to Supabase", card **On**, "Synced <now> · N records", weekly backup made.
- [ ] Supabase → Table editor → schema `myfin`: `books` has one row (`com.myfin.my_fin_tracker.dev`), `rows` has the records. Storage → bucket `myfin-files` → `<app id>/backups/` has one `.mft`, `receipts/` has your photos.
- [ ] Add an expense, wait ~5 seconds: "Synced" time moves on. Airplane mode → add one → card says it can't reach the database; back online, reopen the app → synced.
- [ ] **Restore from cloud** lists "Synced copy · My Fin (dev)" and "Weekly backup · …". Cancel unless you mean it.
- [ ] Production app: connect the same project → it gets its own book (`com.myfin.my_fin_tracker`); the dev book is untouched.
- [ ] Moving dev data into production (when you decide to): in production → Restore from cloud → "Synced copy · My Fin (dev)" → Restore. Then production syncs its own book with that data.
- [ ] **Turn off**: card back to Connect; the data stays in Supabase.

## 34. New in 1.12.0: hand-off between devices

Needs two devices with the **dev** app, both connected to the same Supabase project (they share the book `com.myfin.my_fin_tracker.dev`). Until the PC version exists, a second Android phone or an emulator stands in for the PC.
- [ ] Device A: add an expense, wait ~5 s (synced). Device B (no changes of its own): open it → message "Loaded the newer data from Phone…", the expense is there.
- [ ] Device B: change the expense's note; Device A: switch back to the app (or wait 2 minutes) → it loads B's change.
- [ ] Both: put A in airplane mode, change something on A and something else on B; A back online and opened → **Needs you**: "Both this device and the cloud changed". **Use the cloud copy** → A shows B's data; Automatic backup has a new file from before.
- [ ] Repeat, but choose **Use this device's data** → B loads A's data when opened.
- [ ] Dark mode on A only: B stays light after syncing. Change the leftover rule on A: B gets it.

## 35. New in 1.13.0: the desktop app (Windows, Linux)

Get the build from GitHub → Actions → "Desktop build" for tag v1.13.0 → Artifacts (Windows zip, Linux tar.gz). Unzip anywhere and run `my_fin_tracker.exe` / `my_fin_tracker`. These builds use the **production** book; try it with a test Supabase project first if you are unsure.
- [ ] Window title "My Fin Tracker", the green ৳ icon in the taskbar; the window can't be made smaller than about 1024 × 680.
- [ ] Settings (gear, bottom left) → Backup & restore → Connect Supabase (same details as the phone). An empty PC loads the phone's data by itself: "Loaded the newer data from Phone".
- [ ] Home matches the phone: Left to spend after bills, Left to spend, Spent of budget, Floating, bills.
- [ ] Quick add on Home: type 350, click a category, Enter → saved, the form is empty again; the phone gets it after it syncs (switch back to the phone app).
- [ ] Over-budget category → "Move budget to cover it"; a bill → Pay; Floating → Move to a pot; on the salary day "Has your salary arrived?" → Yes, record it.
- [ ] Ctrl+N opens Quick add on any tab; Ctrl+Shift+D switches dark mode; the phone stays as it was.
- [ ] Settings: App lock (Windows Hello) on → close and reopen asks for it. Linux says the lock isn't available.
- [ ] Sync button at the top right shows "Synced today, hh:mm"; click → syncs.
- [ ] Receipt: Quick add → note field photo icon → a file chooser opens (no camera).

## 36. New in 1.14.0: in-app updates (phone, dev app, Windows, Linux)

Needs the GitHub secrets (docs/ai/workflow.md) and a later version (1.14.1) released by tag.
- [ ] GitHub → Actions → Release for the tag is green; Releases has the 4 files; Supabase → Storage → `myfin-releases/<version>/`; table `myfin.releases` has a row.
- [ ] Dev app on the phone: a message "My Fin Tracker x.y.z is ready" → Update → What's new shows → Update now → (first time) allow installs from My Fin → Update now again → Android installer → Install. Data unchanged (row counts), version in More → About is the new one.
- [ ] Production app: the same, with the release-key build.
- [ ] Windows (unzipped into a folder of yours): rail shows "Update x.y.z" → Update now → the app closes and opens again on the new version; the old copy is in `<folder>.old`.
- [ ] Linux: the same.
- [ ] Offline: Update now says it can't download; the app keeps working.

## 37. New in 1.15.0: desktop pages, Income (phone and PC)

PC:
- [ ] Home → What your money is for: the top bar is coloured (Monthly budget, each pot from the plan, To Floating); "<month> income as planned: ৳…" matches the Monthly plan; below, All your money now.
- [ ] Rail: Home, Spend, Income, Save, Loans, More (and the gear).
- [ ] Spend fills the window: 4 figures, the category table with sub-categories, Used bars, vs last month. Click a row → menu (entries, move budget, save to pot, pay into pot) works. Last 12 months chart, this month's expenses table.
- [ ] Save: 4 figures, savings line and "Added each month" bars, a card per pot/goal → opens the pot.
- [ ] Loans: 3 figures, 3 columns, New loan; closed loans below.
- [ ] More: tiles open their screens; Rules change; no Load example / Delete all.
Phone and PC:
- [ ] Phone: More → Income (under Backup). PC: Income in the rail.
- [ ] "Income this year so far" = the sum of this year's income entries since 1 July; "Last year by now" and the % change; month bars this year vs last year.
- [ ] By type rows add up to the total; a refund shows under Other money in, not in the total.
- [ ] ‹ goes to 2025-26 ("Income in 2025-26"); › back.

## 38. New in 1.15.1: Windows build fixed

- [ ] GitHub → Actions → Release for v1.15.1 is green (Windows too); the release has the Windows zip.
- [ ] Windows: unzip, run, Windows Hello lock still works (Settings → App lock).

## 39. New in 1.15.2: dev app small enough to publish

- [ ] Actions → Release: the upload step has no 400.
- [ ] Phone: the release APK is uploaded too (needs `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASS`).
- [ ] (Changed after 1.15.2: the dev app is no longer released; install it with adb as before.)

## 40. New in 1.15.3: release workflow without the dev app

- [ ] Actions → Release v1.15.3 green: phone app, Windows zip and Linux tar.gz uploaded; GitHub release v1.15.3 has the 3 files; `myfin.releases` has the 1.15.3 row.
- [ ] A device on 1.14.0+ with the cloud connected: More → About (phone) or the rail (PC) offers 1.15.3 → Update now works.

## 41. New in 1.15.4: phone app in the release

- [ ] Actions → Release v1.15.4 → android job: no "Missing repository secret" warning; Supabase Storage `myfin-releases/1.15.4/` has `my-fin-tracker-1.15.4-arm64.apk`.
- [ ] Phone (on 1.14.0+): More → About offers 1.15.4 → Update now → allow installs from My Fin once → installs; data kept.

## 42. New in 1.16.0: cash and accounts on the PC's Home, expenses from Spend

PC:
- [ ] Home → under Floating: **Cash drawer** shows the cash in hand, what it is for, and when it was last counted. **Open or count cash** opens the drawer.
- [ ] Below it, **Where your money is** lists each account; the total equals All your money now. **Match balance** opens.
- [ ] Spend → click a category's row (or its ⋮) → **Add an expense from This month** → type the amount → Enter: Spent goes up and Left goes down by that amount.
- [ ] The same on a section with sub-categories asks which one first.
- [ ] The same on an unpaid bill says **Pay ৳… from This month** and is filled in with what is left to pay.

## 43. New in 1.17.0: the PC's Save page as a table

PC:
- [ ] Save → every pot and goal is a row; the **Total** under Saved equals **In pots and goals** at the top.
- [ ] Click **Saved**: biggest first, with an arrow. Again: smallest first. A third time: your own order.
- [ ] The other columns sort too (names A to Z first, dates soonest first, Status: Behind first). Rows with nothing in that column stay at the bottom.
- [ ] Click a row → the pot opens.
- [ ] In a narrow window the table scrolls sideways.

## 44. New in 1.18.0: the new month starts when the old one is closed

Update every device first: an older version still releases the money on the 1st.

Phone and PC, before closing December:
- [ ] Home says **December 2026**, *Over, not closed yet*, with December's left to spend and no "a day" figure.
- [ ] January's money shows as **Held for January**, not in This month (also if it had already moved in on 1 January).
- [ ] Spend shows December's budgets. The phone's widgets say December.
- [ ] Add an expense with + dated today: December's figures don't change; the Close card says how much was already spent since.
Then **Close December 2026**:
- [ ] Home changes to **January 2027** at once, with January's income, budgets and bills.
- [ ] Entries has exactly one *Income for January 2027*, dated 1 January.
- [ ] On 1 February: the same again, January stays until closed.

## 45. New in 1.19.0: edit, archive and delete a pot or goal from its page

Phone and PC:
- [ ] Save → open a goal → **Edit** → change **Target amount** → Save: the % and target change, the saved money doesn't.
- [ ] A pot holding money: Archived is off and says why; Delete is off.
- [ ] A pot with history that holds ৳0: **Archived** → Save: gone from Save and the pickers, crossed out in More → Accounts & pots, entries kept. Tap it there to bring it back.
- [ ] A pot never used: **Delete** → confirm → gone.
- [ ] A pot in the Monthly plan can be neither archived nor deleted.

## 46. New in 1.19.1: your average on the PC's day-by-day chart

PC:
- [ ] Home → Day by day: the dashed line is the budget a day; the solid line is what you spend a day on average (fixed bills left out): dark at or under the budget, red over it.
- [ ] Check: the month's spending without fixed bills ÷ the days so far = the average shown.

## Issues

| # | Section | What I did | Expected | What happened |
|---|---------|-----------|----------|---------------|
| 1 |         |           |          |               |
