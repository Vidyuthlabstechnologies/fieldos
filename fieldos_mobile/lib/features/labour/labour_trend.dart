/// Labour this week against last week, by trade: days of pay from the same
/// day register the wage sheet uses (punches, or marks by hand), so the card
/// always agrees with the wage sheet. It says what changed, not what was
/// planned: FieldOS has no manpower plan to compare with.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fieldos_mobile/core/format.dart';
import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/labour/day_register.dart';
import 'package:fieldos_mobile/features/workers/worker_calendar.dart' show fmtDays;
import 'package:fieldos_mobile/l10n/language.dart';
import 'package:fieldos_mobile/providers.dart';

class TradeTrend {
  const TradeTrend(this.trade, this.thisDays, this.prevDays, this.thisCost);
  final String trade;
  final double thisDays;
  final double prevDays;
  final double thisCost;

  /// Whole-number change against the 7 days before; null when there was
  /// nothing before (a new trade on site) or nothing changed.
  int? get percent {
    if (prevDays <= 0) return null;
    final p = ((thisDays - prevDays) / prevDays * 100).round();
    return p == 0 ? null : p;
  }

  bool get isNew => prevDays <= 0 && thisDays > 0;
}

class LabourTrend {
  const LabourTrend(this.trades);
  final List<TradeTrend> trades;

  double get thisDays => trades.fold(0, (s, t) => s + t.thisDays);
  double get prevDays => trades.fold(0, (s, t) => s + t.prevDays);
  double get thisCost => trades.fold(0, (s, t) => s + t.thisCost);
  bool get isEmpty => trades.isEmpty;
}

/// The 7 days ending on [today] against the 7 before, per trade. Trades with
/// no days in either week are left out; biggest first.
LabourTrend labourTrend({
  required List<Worker> workers,
  required List<LabourAttendanceData> punches,
  required List<AttendanceMark> marks,
  required DateTime today,
}) {
  final end = DateTime(today.year, today.month, today.day);
  final now = <String, double>{};
  final before = <String, double>{};
  final cost = <String, double>{};
  for (var i = 0; i < 14; i++) {
    final day = DateTime(end.year, end.month, end.day - i);
    final rows = buildRegister(workers: workers, punches: punches, marks: marks, day: day);
    for (final r in rows.where((r) => r.present)) {
      final t = tradeOf(r.worker);
      if (i < 7) {
        now[t] = (now[t] ?? 0) + r.units;
        cost[t] = (cost[t] ?? 0) + r.cost;
      } else {
        before[t] = (before[t] ?? 0) + r.units;
      }
    }
  }
  final names = {...now.keys, ...before.keys};
  final out = [for (final t in names) TradeTrend(t, now[t] ?? 0, before[t] ?? 0, cost[t] ?? 0)]
    ..sort((a, b) {
      final c = b.thisDays.compareTo(a.thisDays);
      return c != 0 ? c : a.trade.compareTo(b.trade);
    });
  return LabourTrend(out);
}

String changeLabel(TradeTrend t) {
  if (t.isNew) return tr('new this week');
  final p = t.percent;
  if (p == null) return tr('same as before');
  return p > 0 ? trf('up {n}%', {'n': p}) : trf('down {n}%', {'n': -p});
}

/// The card on the Labour tab. Wage figures only when [showCost] (people
/// who may see wages).
class LabourTrendCard extends ConsumerWidget {
  const LabourTrendCard({super.key, required this.projectId, this.showCost = false, this.now});
  final String projectId;
  final bool showCost;
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workers = ref.watch(workersProvider(projectId)).value;
    final punches = ref.watch(attendanceProvider(projectId)).value;
    final marks = ref.watch(attendanceMarksProvider(projectId)).value;
    if (workers == null || punches == null || marks == null) return const SizedBox.shrink();
    final trend = labourTrend(workers: workers, punches: punches, marks: marks, today: now ?? DateTime.now());
    if (trend.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      key: const Key('labour-trend'),
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Labour this week'), style: theme.textTheme.titleMedium),
          Text(tr('Days of pay by trade, last 7 days against the 7 before.'), style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          for (final t in trend.trades)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text('${tr(t.trade)} · ${trf('{n} days worked', {'n': fmtDays(t.thisDays)})}')),
                Text(changeLabel(t), style: theme.textTheme.bodySmall),
              ]),
            ),
          if (showCost && trend.thisCost > 0) ...[
            const Divider(),
            Text(trf('{days} days of pay · {amount}', {'days': fmtDays(trend.thisDays), 'amount': rupees(trend.thisCost, paise: true)})),
          ],
        ]),
      ),
    );
  }
}
