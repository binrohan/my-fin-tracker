import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../data/database.dart';
import '../../ledger/income.dart';
import '../../ledger/ledger.dart';
import '../../ledger/tax.dart';
import '../../ui/charts.dart';
import '../../ui/widgets.dart';
import '../entries/entries_screen.dart';

/// All money in over an income year (July to June, as for tax): month by
/// month and by type, compared with last year. One screen for the phone and,
/// on a wide window, laid out as a desktop page.
class IncomeScreen extends ConsumerStatefulWidget {
  const IncomeScreen({super.key, this.embedded = false});

  /// Shown as a desktop tab (no back arrow of its own).
  final bool embedded;

  @override
  ConsumerState<IncomeScreen> createState() => _IncomeScreenState();
}

class _IncomeScreenState extends ConsumerState<IncomeScreen> {
  int? _startYear;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final current = IncomeYear.of(today);
    final year = IncomeYear(_startYear ?? current.startYear);
    final body = LedgerBuilder(
      builder: (context, ledger) {
        final r = IncomeReport.of(ledger, year, today);
        final yearSwitch = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Year before',
              onPressed: () => setState(() => _startYear = year.startYear - 1),
              icon: const Icon(Icons.chevron_left),
            ),
            Text(year.label, style: const TextStyle(fontWeight: FontWeight.w700)),
            IconButton(
              tooltip: 'Year after',
              onPressed: year.startYear >= current.startYear
                  ? null
                  : () => setState(() => _startYear = year.startYear + 1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        );
        return LayoutBuilder(
          builder: (context, c) => c.maxWidth >= 1000
              ? _Wide(
                  report: r,
                  ledger: ledger,
                  yearSwitch: yearSwitch,
                  current: year.startYear == current.startYear,
                )
              : _Narrow(
                  report: r,
                  ledger: ledger,
                  yearSwitch: yearSwitch,
                  current: year.startYear == current.startYear,
                ),
        );
      },
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('Income')),
      body: body,
    );
  }
}

const _monthLabels = [
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
];

String _share(double? s) => s == null ? '' : '${s >= 0 ? '+' : '−'}${(s.abs() * 100).round()}%';

class _Summary extends StatelessWidget {
  const _Summary({required this.report, required this.current});

  final IncomeReport report;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final r = report;
    final up = (r.changeShare ?? 0) >= 0;
    return SectionCard(
      children: [
        Label(current ? 'Income this year so far' : 'Income in ${r.year.label}'),
        Money(r.total, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${current ? 'Last year by now' : 'The year before'}: ${formatTaka(r.lastYearSoFar)}',
              style: TextStyle(color: status.muted),
            ),
            if (r.changeShare != null)
              StatusChip(_share(r.changeShare), tone: up ? ChipTone.good : ChipTone.warn),
          ],
        ),
        if (current)
          Text(
            'Last year in all: ${formatTaka(r.lastYearTotal)} · '
            '≈ ${formatTaka(r.perMonth)} a month so far',
            style: TextStyle(color: status.muted, fontSize: 13),
          ),
      ],
    );
  }
}

class _Chart extends StatelessWidget {
  const _Chart({required this.report, this.height = 150});

  final IncomeReport report;
  final double height;

  @override
  Widget build(BuildContext context) => SectionCard(
    children: [
      Label('Month by month · ${report.year.label}'),
      YearBars(
        labels: _monthLabels,
        current: report.months,
        previous: report.lastYearMonths,
        height: height,
        currentLabel: report.year.label,
        previousLabel: IncomeYear(report.year.startYear - 1).label,
      ),
    ],
  );
}

class _ByType extends StatelessWidget {
  const _ByType({required this.report, required this.current});

  final IncomeReport report;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    Widget head(String t) => Text(
      t,
      textAlign: TextAlign.end,
      style: TextStyle(color: status.muted, fontSize: 12, fontWeight: FontWeight.w600),
    );
    Widget row(MoneyInLine l) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(
            flex: 3,
            child: Text(
              formatTaka(l.thisYear),
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              formatTaka(l.lastYearSoFar),
              textAlign: TextAlign.end,
              style: TextStyle(color: status.muted),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              l.lastYearSoFar == 0 ? '' : _share(l.change / l.lastYearSoFar),
              textAlign: TextAlign.end,
              style: TextStyle(color: l.change >= 0 ? status.good : status.warn, fontSize: 13),
            ),
          ),
        ],
      ),
    );
    return SectionCard(
      children: [
        const Label('By type'),
        Row(
          children: [
            const Expanded(flex: 3, child: SizedBox()),
            Expanded(flex: 3, child: head(current ? 'So far' : 'Year')),
            Expanded(flex: 3, child: head(current ? 'Last year by now' : 'Year before')),
            const Expanded(flex: 2, child: SizedBox()),
          ],
        ),
        if (report.byType.isEmpty)
          Text('No income recorded in this year.', style: TextStyle(color: status.muted)),
        for (final l in report.byType) row(l),
        if (report.other.isNotEmpty) ...[
          const Divider(),
          const Label('Other money in'),
          Text(
            'Not income: money coming back or borrowed.',
            style: TextStyle(color: status.muted, fontSize: 12),
          ),
          for (final l in report.other) row(l),
        ],
      ],
    );
  }
}

class _Entries extends StatelessWidget {
  const _Entries({required this.report, required this.ledger, this.limit});

  final IncomeReport report;
  final Ledger ledger;
  final int? limit;

  String _where(Entry e) => {
    for (final l in ledger.postingsOf(e.id))
      if (ledger.accounts[l.accountId] case final a? when a.type.isLiquid) a.name,
  }.join(', ');

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final shown = limit == null ? report.entries : report.entries.take(limit!).toList();
    final children = <Widget>[];
    String? month;
    for (final e in shown) {
      final m = DateFormat.yMMMM().format(e.date);
      if (m != month) {
        month = m;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 2),
            child: Text(
              m,
              style: TextStyle(color: status.muted, fontWeight: FontWeight.w600, fontSize: 12),
            ),
          ),
        );
      }
      children.add(
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => showEntryDetails(context, e),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              spacing: 10,
              children: [
                SizedBox(
                  width: 48,
                  child: Text(DateFormat.d().format(e.date), style: TextStyle(color: status.muted)),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ledger.categories[e.categoryId]?.name ?? 'Income',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        [
                          _where(e),
                          if (e.note.isNotEmpty) e.note,
                        ].where((s) => s.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: status.muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Money(e.amount, showPlus: true, color: status.good),
              ],
            ),
          ),
        ),
      );
    }
    return SectionCard(
      children: [
        Row(
          children: [
            Expanded(child: Label('Income entries · ${report.entries.length}')),
            if (limit != null && report.entries.length > limit!)
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text('Income ${report.year.label}')),
                      body: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: _Entries(report: report, ledger: ledger),
                      ),
                    ),
                  ),
                ),
                child: const Text('See all'),
              ),
          ],
        ),
        if (report.entries.isEmpty)
          Text('No income recorded in this year.', style: TextStyle(color: status.muted)),
        ...children,
      ],
    );
  }
}

class _Narrow extends StatelessWidget {
  const _Narrow({
    required this.report,
    required this.ledger,
    required this.yearSwitch,
    required this.current,
  });

  final IncomeReport report;
  final Ledger ledger;
  final Widget yearSwitch;
  final bool current;

  @override
  Widget build(BuildContext context) => PageList(
    children: [
      ScreenHeader('Income', subtitle: 'July to June, as for tax', trailing: yearSwitch),
      _Summary(report: report, current: current),
      _Chart(report: report),
      _ByType(report: report, current: current),
      _Entries(report: report, ledger: ledger, limit: 15),
    ],
  );
}

class _Wide extends StatelessWidget {
  const _Wide({
    required this.report,
    required this.ledger,
    required this.yearSwitch,
    required this.current,
  });

  final IncomeReport report;
  final Ledger ledger;
  final Widget yearSwitch;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 18,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Income',
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'All money in, July to June (the income year for tax)',
                      style: TextStyle(color: status.muted),
                    ),
                  ],
                ),
              ),
              yearSwitch,
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 20,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 18,
                  children: [
                    _Summary(report: report, current: current),
                    _Chart(report: report, height: 200),
                    _Entries(report: report, ledger: ledger),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: _ByType(report: report, current: current),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
