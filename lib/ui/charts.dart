import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../core/money.dart';

/// One bar: what was spent in a month, against that month's budget.
typedef MonthBar = ({String label, Poisha actual, Poisha budget, bool current});

/// Spending per month as bars, with a tick for each month's budget.
/// Over-budget months are red; the month in progress is lighter.
class MonthBars extends StatelessWidget {
  const MonthBars({super.key, required this.bars, this.height = 120});

  final List<MonthBar> bars;
  final double height;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final top = bars.fold<Poisha>(
      1,
      (m, b) => [m, b.actual, b.budget].reduce((a, c) => a > c ? a : c),
    );
    final summary = bars
        .map(
          (b) =>
              '${b.label}: ${formatTaka(b.actual)}${b.budget > 0 ? ' of ${formatTaka(b.budget)}' : ''}',
        )
        .join('; ');

    return Semantics(
      label: 'Spending by month. $summary',
      child: ExcludeSemantics(
        child: Column(
          children: [
            SizedBox(
              height: height,
              child: CustomPaint(
                size: Size.infinite,
                painter: _BarsPainter(
                  bars: bars,
                  top: top,
                  bar: accent,
                  over: status.bad,
                  tick: StatusColors.of(context).muted,
                  grid: status.line,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                for (final b in bars)
                  Expanded(
                    child: Text(
                      b.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: status.muted,
                        fontWeight: b.current ? FontWeight.w700 : null,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.bars,
    required this.top,
    required this.bar,
    required this.over,
    required this.tick,
    required this.grid,
  });

  final List<MonthBar> bars;
  final Poisha top;
  final Color bar, over, tick, grid;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), gridPaint);
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), gridPaint);

    final slot = size.width / bars.length;
    final width = slot * .46;
    for (final (i, b) in bars.indexed) {
      final x = slot * i + (slot - width) / 2;
      final h = size.height * b.actual / top;
      final isOver = b.budget > 0 && b.actual > b.budget;
      final paint = Paint()..color = (isOver ? over : bar).withValues(alpha: b.current ? .55 : 1);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, size.height - h, width, h),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        ),
        paint,
      );
      if (b.budget > 0) {
        final y = size.height - size.height * b.budget / top;
        canvas.drawLine(
          Offset(x - 4, y),
          Offset(x + width + 4, y),
          Paint()
            ..color = tick
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.bars != bars || old.bar != bar;
}

/// Two bars a month: this year (accent) beside last year (grey), e.g.
/// income July to June. Hover or long-press a month for the figures.
class YearBars extends StatelessWidget {
  const YearBars({
    super.key,
    required this.labels,
    required this.current,
    required this.previous,
    this.height = 150,
    this.currentLabel = 'This year',
    this.previousLabel = 'Last year',
  });

  final List<String> labels;
  final List<Poisha> current;
  final List<Poisha> previous;
  final double height;
  final String currentLabel;
  final String previousLabel;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final top = [...current, ...previous, 1].reduce((a, b) => a > b ? a : b);
    Widget legend(Color c, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
        ),
        Text(text, style: TextStyle(fontSize: 12, color: status.muted)),
      ],
    );
    return Semantics(
      label: [
        for (var i = 0; i < labels.length; i++)
          '${labels[i]}: ${formatTaka(current[i])}, last year ${formatTaka(previous[i])}',
      ].join('; '),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Wrap(
              spacing: 16,
              children: [legend(accent, currentLabel), legend(status.line, previousLabel)],
            ),
            SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: Tooltip(
                        message:
                            '${labels[i]}: ${formatTaka(current[i])}\n$previousLabel: ${formatTaka(previous[i])}',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            spacing: 2,
                            children: [
                              for (final (v, c) in [
                                (current[i], accent),
                                (previous[i], status.line),
                              ])
                                Expanded(
                                  child: Container(
                                    height: v == 0 ? 0 : (height * v / top).clamp(2, height),
                                    decoration: BoxDecoration(
                                      color: c,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(3),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Row(
              children: [
                for (final l in labels)
                  Expanded(
                    child: Text(
                      l,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: status.muted),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A value over time as a line with a soft fill (e.g. savings at each
/// month end). [labels] under the first, middle and last point.
class TrendLine extends StatelessWidget {
  const TrendLine({super.key, required this.labels, required this.values, this.height = 150});

  final List<String> labels;
  final List<Poisha> values;
  final double height;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Semantics(
      label: [for (var i = 0; i < labels.length; i++) '${labels[i]}: ${formatTaka(values[i])}']
          .join('; '),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            SizedBox(
              height: height,
              child: CustomPaint(
                painter: _TrendPainter(values: values, line: accent, grid: status.line),
              ),
            ),
            Row(
              children: [
                for (final l in labels)
                  Expanded(
                    child: Text(
                      l,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: status.muted),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({required this.values, required this.line, required this.grid});

  final List<Poisha> values;
  final Color line, grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final f in [0.0, .5, 1.0]) {
      canvas.drawLine(Offset(0, size.height * f), Offset(size.width, size.height * f), gridPaint);
    }
    final top = values.reduce((a, b) => a > b ? a : b);
    final bottom = values.reduce((a, b) => a < b ? a : b);
    final low = bottom > 0 ? (bottom * .8).floor() : bottom;
    final range = (top - low) == 0 ? 1 : top - low;
    final slot = size.width / values.length;
    Offset at(int i) =>
        Offset(slot * i + slot / 2, size.height - size.height * (values[i] - low) / range * .92);
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    final fill = Path.from(path)
      ..lineTo(at(values.length - 1).dx, size.height)
      ..lineTo(at(0).dx, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = line.withValues(alpha: .12));
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(at(i), i == values.length - 1 ? 4.5 : 3, Paint()..color = line);
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.values != values || old.line != line;
}
