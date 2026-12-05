/// Labour this week against last week, by trade: days of pay from the same
/// day register the wage sheet uses (punches, or marks by hand), so the card
/// always agrees with the wage sheet. Where the owner or a project manager
/// has set the manpower plan (days of pay per week, per trade), each trade
/// also shows its days against that plan; without a plan it says what
/// changed against the week before.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fieldos_mobile/core/format.dart';
import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/labour/day_register.dart';
import 'package:fieldos_mobile/features/workers/worker_calendar.dart' show fmtDays;
import 'package:fieldos_mobile/features/labour/manpower_plan_dialog.dart';
import 'package:fieldos_mobile/l10n/language.dart';
import 'package:fieldos_mobile/auth/auth_service.dart' show Roles;
import 'package:fieldos_mobile/providers.dart';

class TradeTrend {
  const TradeTrend(this.trade, this.thisDays, this.prevDays, this.thisCost, [this.plan]);
  final String trade;
  final double thisDays;
  final double prevDays;
  final double thisCost;

  /// Planned days of pay for the week, when the site has a plan for this trade.
  final double? plan;

  /// Days worked as a whole-number percent of the plan; null without one.
  int? get planPercent => plan == null || plan! <= 0 ? null : (thisDays / plan! * 100).round();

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
  Map<String, double> plan = const {},
}) {
  String norm(String t) => t.trim().toLowerCase();
  final planned = {for (final e in plan.entries) norm(e.key): e};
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
  // A planned trade shows even in a week nobody of that trade came.
  final display = {for (final t in {...now.keys, ...before.keys}) norm(t): t};
  for (final e in planned.entries) {
    display.putIfAbsent(e.key, () => tradeLabel(e.value.key));
  }
  final out = [
    for (final e in display.entries)
      TradeTrend(e.value, now[e.value] ?? 0, before[e.value] ?? 0, cost[e.value] ?? 0, planned[e.key]?.value)
  ]
    ..sort((a, b) {
      final c = b.thisDays.compareTo(a.thisDays);
      return c != 0 ? c : a.trade.compareTo(b.trade);
    });
  return LabourTrend(out);
}

/// "mason " as it is listed on the register: "Mason".
String tradeLabel(String t) {
  final r = t.trim();
  return r.isEmpty ? 'Other' : r[0].toUpperCase() + r.substring(1);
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
    final plan = ref.watch(manpowerPlanProvider(projectId)).value ?? const <String, double>{};
    final trend = labourTrend(workers: workers, punches: punches, marks: marks, today: now ?? DateTime.now(), plan: plan);
    final canPlan = Roles.canApprove(ref.watch(sessionProvider).role);
    if (trend.isEmpty && !canPlan) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      key: const Key('labour-trend'),
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Labour this week'), style: theme.textTheme.titleMedium),
          Text(
              plan.isEmpty
                  ? tr('Days of pay by trade, last 7 days against the 7 before.')
                  : tr('Days of pay by trade, last 7 days against the plan.'),
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          for (final t in trend.trades)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text('${tr(t.trade)} · ${trf('{n} days worked', {'n': fmtDays(t.thisDays)})}')),
                Text(
                    t.plan != null
                        ? trf('{done} of {plan} planned · {pct}%',
                            {'done': fmtDays(t.thisDays), 'plan': fmtDays(t.plan!), 'pct': t.planPercent ?? 0})
                        : changeLabel(t),
                    style: theme.textTheme.bodySmall),
              ]),
            ),
          if (trend.isEmpty) Text(tr('No attendance this week.'), style: theme.textTheme.bodySmall),
          if (canPlan)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('set-manpower-plan'),
                icon: const Icon(Icons.edit_calendar_outlined),
                label: Text(tr('Set the plan')),
                onPressed: () => editManpowerPlan(context, ref, projectId, [...trend.trades.map((t) => t.trade)]),
              ),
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
