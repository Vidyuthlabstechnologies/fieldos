/// The manpower plan: one planned figure per trade, the newest wins, edits
/// and clears are queued for the cloud, and the server's columns map back.
library;

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/sync/site_execution_sync.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.memory());
  tearDown(() => db.close());

  test('plans are per trade (case does not matter), edits update the same row, 0 clears', () async {
    final x = db.siteOpsDao;
    await x.setManpower(projectId: 'p1', trade: 'Mason', daysPerWeek: 30, by: 'u1', now: DateTime(2026, 12, 1));
    await x.setManpower(projectId: 'p1', trade: ' mason ', daysPerWeek: 36, by: 'u1', now: DateTime(2026, 12, 2));
    await x.setManpower(projectId: 'p1', trade: 'Helper', daysPerWeek: 12.5, by: 'u1');
    await x.setManpower(projectId: 'p2', trade: 'Mason', daysPerWeek: 5, by: 'u1');
    expect(await x.manpowerPlanFor('p1'), {'Mason': 36.0, 'Helper': 12.5});
    expect(await db.select(db.manpowerPlans).get(), hasLength(3), reason: 'mason edited in place');

    await x.setManpower(projectId: 'p1', trade: 'Helper', daysPerWeek: 0, by: 'u1');
    expect(await x.manpowerPlanFor('p1'), {'Mason': 36.0});
    // Clearing a trade that was never planned adds nothing.
    await x.setManpower(projectId: 'p1', trade: 'Welder', daysPerWeek: 0, by: 'u1');
    expect(await db.select(db.manpowerPlans).get(), hasLength(3));
  });

  test('the newest of two phones\' rows for a trade is the plan', () async {
    await db.into(db.manpowerPlans).insert(ManpowerPlansCompanion.insert(
        id: 'a', projectId: 'p1', trade: 'Mason', daysPerWeek: 10, setBy: 'u1', updatedAt: Value(DateTime(2026, 12, 1))));
    await db.into(db.manpowerPlans).insert(ManpowerPlansCompanion.insert(
        id: 'b', projectId: 'p1', trade: 'mason', daysPerWeek: 20, setBy: 'u2', updatedAt: Value(DateTime(2026, 12, 3))));
    expect(await db.siteOpsDao.manpowerPlanFor('p1'), {'mason': 20.0});
  });

  test('bad input is refused', () async {
    final x = db.siteOpsDao;
    await expectLater(x.setManpower(projectId: 'p1', trade: '  ', daysPerWeek: 5, by: 'u1'), throwsA(isA<ExecutionRefused>()));
    await expectLater(x.setManpower(projectId: 'p1', trade: 'Mason', daysPerWeek: -1, by: 'u1'), throwsA(isA<ExecutionRefused>()));
    await expectLater(x.setManpower(projectId: 'p1', trade: 'Mason', daysPerWeek: 1001, by: 'u1'), throwsA(isA<ExecutionRefused>()));
    expect(await db.select(db.manpowerPlans).get(), isEmpty);
  });

  test('every change is queued for the cloud with the server\'s column names, and reads back', () async {
    await db.siteOpsDao.setManpower(projectId: 'p1', trade: 'Mason', daysPerWeek: 30, by: 'u1');
    await db.siteOpsDao.setManpower(projectId: 'p1', trade: 'Mason', daysPerWeek: 36, by: 'u1');
    final queued = await db.select(db.syncOutbox).get();
    expect(queued.map((q) => (q.targetTable, q.operation)), [('site_manpower_plan', 'insert'), ('site_manpower_plan', 'update')]);
    final payload = jsonDecode(queued.last.payload) as Map<String, dynamic>;
    expect(payload.keys, containsAll(['id', 'project_id', 'trade', 'days_per_week', 'set_by']));
    expect(payload['days_per_week'], 36);
    final back = executionFromRemote('site_manpower_plan', {...payload, 'synced_at': '2026-12-05T10:00:00Z'}) as ManpowerPlan;
    expect((back.trade, back.daysPerWeek, back.projectId), ('Mason', 36.0, 'p1'));
  });
}
