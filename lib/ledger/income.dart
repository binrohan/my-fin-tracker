import '../core/money.dart';
import '../data/database.dart';
import 'enums.dart';
import 'ledger.dart';
import 'tax.dart';

/// One kind of money in during a year: an income type, or other money in
/// (people paying you back, money borrowed from people, refunds).
class MoneyInLine {
  const MoneyInLine({
    required this.name,
    required this.thisYear,
    required this.lastYearSoFar,
    required this.lastYear,
    this.categoryId,
  });

  final String name;
  final int? categoryId;

  /// This income year so far.
  final Poisha thisYear;

  /// Last income year up to the same day.
  final Poisha lastYearSoFar;

  /// The whole of last income year.
  final Poisha lastYear;

  Poisha get change => thisYear - lastYearSoFar;
}

/// All money in during an income year (July to June, as for tax), month by
/// month and by type, compared with the year before.
///
/// Income is what you recorded as income (salary, bonus, rent…), on the day
/// it arrived, whatever it was planned for. Other money in is kept apart:
/// it is not income.
class IncomeReport {
  const IncomeReport({
    required this.year,
    required this.asOf,
    required this.months,
    required this.lastYearMonths,
    required this.byType,
    required this.other,
    required this.entries,
  });

  final IncomeYear year;

  /// The day "so far" counts to: today in the current year, the last day of
  /// a past one.
  final DateTime asOf;

  /// Income per month, July first (12 values).
  final List<Poisha> months;
  final List<Poisha> lastYearMonths;

  /// Income per type, biggest first.
  final List<MoneyInLine> byType;
  final List<MoneyInLine> other;

  /// This year's income entries, newest first.
  final List<Entry> entries;

  Poisha get total => byType.fold(0, (t, l) => t + l.thisYear);
  Poisha get lastYearSoFar => byType.fold(0, (t, l) => t + l.lastYearSoFar);
  Poisha get lastYearTotal => byType.fold(0, (t, l) => t + l.lastYear);
  Poisha get otherTotal => other.fold(0, (t, l) => t + l.thisYear);

  /// Months of the year with any day up to [asOf].
  int get monthsSoFar {
    final m = (asOf.year * 12 + asOf.month) - (year.start.year * 12 + year.start.month) + 1;
    return m.clamp(0, 12);
  }

  /// Average income per month so far.
  Poisha get perMonth => monthsSoFar == 0 ? 0 : total ~/ monthsSoFar;

  /// The change from last year at the same point, as a share (0.12 = 12 %
  /// more); null when last year had nothing.
  double? get changeShare => lastYearSoFar == 0 ? null : (total - lastYearSoFar) / lastYearSoFar;

  factory IncomeReport.of(Ledger ledger, IncomeYear year, DateTime today) {
    final last = IncomeYear(year.startYear - 1);
    final current = IncomeYear.of(today);
    // Count to today in the current year, to the end of a past year.
    final asOf = year.startYear >= current.startYear
        ? DateTime(today.year, today.month, today.day)
        : year.end.subtract(const Duration(days: 1));
    final sameDayLastYear = DateTime(asOf.year - 1, asOf.month, asOf.day);

    int monthIndex(DateTime d, IncomeYear y) =>
        (d.year * 12 + d.month) - (y.start.year * 12 + y.start.month);
    bool upTo(DateTime d, DateTime limit) => !DateTime(d.year, d.month, d.day).isAfter(limit);

    final months = List<Poisha>.filled(12, 0);
    final lastMonths = List<Poisha>.filled(12, 0);
    final types = <int?, ({Poisha now, Poisha soFar, Poisha full})>{};
    void addType(int? id, {Poisha now = 0, Poisha soFar = 0, Poisha full = 0}) {
      final t = types[id] ?? (now: 0, soFar: 0, full: 0);
      types[id] = (now: t.now + now, soFar: t.soFar + soFar, full: t.full + full);
    }

    // Other money in, by kind.
    const collected = 'Paid back to you';
    const borrowed = 'Borrowed from people';
    const refunds = 'Refunds';
    final other = {
      for (final k in [collected, borrowed, refunds]) k: (now: 0, soFar: 0, full: 0),
    };
    void addOther(String kind, DateTime d, Poisha amount) {
      final t = other[kind]!;
      if (year.contains(d) && upTo(d, asOf)) {
        other[kind] = (now: t.now + amount, soFar: t.soFar, full: t.full);
      } else if (last.contains(d)) {
        other[kind] = (
          now: t.now,
          soFar: t.soFar + (upTo(d, sameDayLastYear) ? amount : 0),
          full: t.full + amount,
        );
      }
    }

    final loanKinds = {for (final l in ledger.loans) l.id: l.kind};
    final entries = <Entry>[];
    for (final e in ledger.entries) {
      final inThis = year.contains(e.date) && upTo(e.date, asOf);
      final inLast = last.contains(e.date);
      if (!inThis && !inLast) continue;
      switch (e.type) {
        case EntryType.income:
          if (inThis) {
            months[monthIndex(e.date, year)] += e.amount;
            addType(e.categoryId, now: e.amount);
            entries.add(e);
          } else {
            lastMonths[monthIndex(e.date, last)] += e.amount;
            addType(
              e.categoryId,
              soFar: upTo(e.date, sameDayLastYear) ? e.amount : 0,
              full: e.amount,
            );
          }
        case EntryType.collect:
          addOther(collected, e.date, e.amount);
        case EntryType.borrow when loanKinds[e.loanId] == LoanKind.borrowed:
          addOther(borrowed, e.date, e.amount);
        case EntryType.expense when e.amount < 0:
          addOther(refunds, e.date, -e.amount);
        default:
          break;
      }
    }
    entries.sort((a, b) {
      final d = b.date.compareTo(a.date);
      return d != 0 ? d : b.id.compareTo(a.id);
    });

    final byType =
        [
          for (final MapEntry(key: id, value: t) in types.entries)
            MoneyInLine(
              name: ledger.categories[id]?.name ?? 'Income',
              categoryId: id,
              thisYear: t.now,
              lastYearSoFar: t.soFar,
              lastYear: t.full,
            ),
        ]..sort(
          (a, b) => b.thisYear != a.thisYear
              ? b.thisYear.compareTo(a.thisYear)
              : b.lastYear.compareTo(a.lastYear),
        );

    return IncomeReport(
      year: year,
      asOf: asOf,
      months: months,
      lastYearMonths: lastMonths,
      byType: byType,
      other: [
        for (final MapEntry(key: name, value: t) in other.entries)
          if (t.now != 0 || t.full != 0)
            MoneyInLine(name: name, thisYear: t.now, lastYearSoFar: t.soFar, lastYear: t.full),
      ],
      entries: entries,
    );
  }
}
