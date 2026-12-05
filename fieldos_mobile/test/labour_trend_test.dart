/// Labour this week against last week, by trade.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/labour/labour_trend.dart';
import 'package:fieldos_mobile/l10n/language.dart';

Worker _w(String id, String name, String role, double wage) => Worker(
    id: id, projectId: 'p', name: name, role: role, dailyWage: wage, status: 'active', createdAt: DateTime(2026, 11));

AttendanceMark _m(String w, String day, double units) => AttendanceMark(
    id: '$w$day', projectId: 'p', workerId: w, day: day, units: units, recordedBy: 'u', updatedAt: DateTime(2026, 12, 5));

void main() {
  tearDown(() => setCurrentLanguage(AppLanguage.en));
  final today = DateTime(2026, 12, 5);
  final mason = _w('m', 'Suresh', 'mason', 900);
  final helper = _w('h', 'Ramesh', 'Helper', 500);

  test('this week against the week before, per trade, biggest first', () {
    final t = labourTrend(
      workers: [mason, helper],
      punches: const [],
      marks: [
        // This week: 5 mason days, 3 helper days (Nov 29 to Dec 5)
        for (final d in ['2026-12-01', '2026-12-02', '2026-12-03', '2026-12-04', '2026-12-05']) _m('m', d, 1),
        for (final d in ['2026-12-03', '2026-12-04', '2026-12-05']) _m('h', d, 1),
        // The week before (Nov 22 to 28): 4 mason days, no helper
        for (final d in ['2026-11-23', '2026-11-24', '2026-11-25', '2026-11-26']) _m('m', d, 1),
        // Older than that is ignored
        _m('m', '2026-11-20', 1),
      ],
      today: today,
    );
    expect(t.trades.map((e) => e.trade), ['Mason', 'Helper']);
    final m = t.trades[0];
    expect((m.thisDays, m.prevDays, m.thisCost), (5, 4, 4500));
    expect(m.percent, 25);
    expect(changeLabel(m), 'up 25%');
    final h = t.trades[1];
    expect(h.isNew, isTrue);
    expect(changeLabel(h), 'new this week');
    expect(t.thisDays, 8);
    expect(t.thisCost, 4500 + 1500);
  });

  test('down, same, and nothing on site', () {
    final t = labourTrend(
      workers: [mason],
      punches: const [],
      marks: [_m('m', '2026-12-05', 1), _m('m', '2026-11-27', 1), _m('m', '2026-11-28', 1)],
      today: today,
    );
    expect(changeLabel(t.trades.single), 'down 50%');
    final same = labourTrend(
      workers: [mason],
      punches: const [],
      marks: [_m('m', '2026-12-05', 1), _m('m', '2026-11-27', 1)],
      today: today,
    );
    expect(changeLabel(same.trades.single), 'same as before');
    expect(labourTrend(workers: [mason], punches: const [], marks: const [], today: today).isEmpty, isTrue);
  });

  test('labels follow the language', () {
    setCurrentLanguage(AppLanguage.hi);
    final t = labourTrend(workers: [mason], punches: const [], marks: [_m('m', '2026-12-05', 2), _m('m', '2026-11-27', 1)], today: today);
    expect(changeLabel(t.trades.single), '100% बढ़ा');
  });

  test('against a plan: percent of plan, planned trades with nobody on site, no plan no percent', () {
    final t = labourTrend(
      workers: [mason, helper],
      punches: const [],
      marks: [for (final d in ['2026-12-03', '2026-12-04', '2026-12-05']) _m('m', d, 1)],
      today: today,
      plan: const {'mason': 6, 'Carpenter': 12},
    );
    final byTrade = {for (final e in t.trades) e.trade: e};
    expect(byTrade['Mason']!.plan, 6);
    expect(byTrade['Mason']!.planPercent, 50);
    expect(byTrade['Carpenter']!.thisDays, 0);
    expect(byTrade['Carpenter']!.planPercent, 0);
    expect(byTrade.containsKey('Helper'), isFalse, reason: 'no plan and no days');
    final noPlan = labourTrend(workers: [mason], punches: const [], marks: [_m('m', '2026-12-05', 1)], today: today);
    expect(noPlan.trades.single.plan, isNull);
    expect(noPlan.trades.single.planPercent, isNull);
  });
}
