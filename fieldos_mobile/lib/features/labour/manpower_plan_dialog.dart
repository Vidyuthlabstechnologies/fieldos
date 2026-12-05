/// The manpower plan: days of pay planned per week for each trade. Owners
/// and project managers set it (the server refuses anyone else).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fieldos_mobile/core/format.dart';
import 'package:fieldos_mobile/core/ui.dart';
import 'package:fieldos_mobile/data/site_execution_dao.dart' show ExecutionRefused;
import 'package:fieldos_mobile/features/labour/day_register.dart' show commonTrades;
import 'package:fieldos_mobile/features/labour/labour_trend.dart' show tradeLabel;
import 'package:fieldos_mobile/features/workers/worker_calendar.dart' show fmtDays;
import 'package:fieldos_mobile/l10n/language.dart';
import 'package:fieldos_mobile/providers.dart';

/// Trades offered in the plan: the usual ones, plus any already planned or
/// on the register this week.
List<String> planTrades(Iterable<String> planned, Iterable<String> onSite) {
  final seen = <String>{};
  final out = <String>[];
  for (final t in [...planned, ...onSite, ...commonTrades.where((t) => t != 'Other')]) {
    final label = tradeLabel(t);
    if (seen.add(label.toLowerCase())) out.add(label);
  }
  return out;
}

Future<void> editManpowerPlan(BuildContext context, WidgetRef ref, String projectId, List<String> onSite) async {
  final db = ref.read(appDatabaseProvider);
  final plan = await db.siteOpsDao.manpowerPlanFor(projectId);
  if (!context.mounted) return;
  final trades = planTrades(plan.keys, onSite);
  final planByName = {for (final e in plan.entries) e.key.toLowerCase(): e.value};
  final fields = {
    for (final t in trades)
      t: TextEditingController(text: planByName[t.toLowerCase()] == null ? '' : fmtDays(planByName[t.toLowerCase()]!)),
  };
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Manpower plan')),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Days of pay planned each week for each trade. Leave blank for none.'),
                style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 8),
            for (final t in trades)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: TextField(
                  key: Key('plan-$t'),
                  controller: fields[t],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr(t), helperText: tr('Days a week')),
                ),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
        FilledButton(key: const Key('plan-save'), onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Save'))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final user = ref.read(sessionProvider).user;
  if (user == null) return;
  try {
    for (final t in trades) {
      final raw = westernDigits(fields[t]!.text.trim().replaceAll(',', ''));
      final had = planByName[t.toLowerCase()];
      if (raw.isEmpty) {
        if (had != null) await db.siteOpsDao.setManpower(projectId: projectId, trade: t, daysPerWeek: 0, by: user.id);
        continue;
      }
      final days = double.tryParse(raw);
      if (days == null) throw ExecutionRefused(tr('Planned days must be between 0 and 1000.'));
      if (days != had) await db.siteOpsDao.setManpower(projectId: projectId, trade: t, daysPerWeek: days, by: user.id);
    }
  } catch (e, st) {
    if (context.mounted) showSnack(context, friendlyError(e, st), error: true);
    ref.invalidate(manpowerPlanProvider(projectId));
    return;
  }
  ref.invalidate(manpowerPlanProvider(projectId));
  if (context.mounted) showSnack(context, tr('Plan saved.'));
}
