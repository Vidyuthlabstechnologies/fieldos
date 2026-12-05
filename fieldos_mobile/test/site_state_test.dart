/// A site's state decides where building work is supplied (IGST Act s.12(3)):
/// the place of supply on the bill, and whether tax splits into CGST and
/// SGST or is IGST. Synced with the project.
library;

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/money/billing_calc.dart';
import 'package:fieldos_mobile/sync/sync_mappers.dart';

void main() {
  const ours = '36ABCDE1234F1Z1'; // Telangana

  test('the site decides whether the supply crosses states', () {
    expect(siteIsInterState(ours, '36'), isFalse);
    expect(siteIsInterState(ours, '29'), isTrue);
    expect(siteIsInterState(ours, null), isNull);
    expect(siteIsInterState('', '29'), isNull);
    expect(siteIsInterState(ours, '98'), isNull, reason: 'not a GST state code');
  });

  test('a site in another state is the place of supply, whatever the client\'s GSTIN says', () {
    // Our client is registered in Telangana but the site is in Karnataka.
    expect(placeOfSupply(ourGstin: ours, clientGstin: '36AAPFU0939F1ZV', interState: true, siteState: '29'),
        ('Karnataka', '29'));
    expect(placeOfSupply(ourGstin: ours, interState: false, siteState: '36'), ('Telangana', '36'));
  });

  test('a bill priced before the site state was set keeps its own place of supply', () {
    // Made as inside-state, but the site is now said to be in Karnataka.
    expect(placeOfSupply(ourGstin: ours, interState: false, siteState: '29'), ('Telangana', '36'));
    // Without our GSTIN there is nothing to disagree with.
    expect(placeOfSupply(ourGstin: '', interState: true, siteState: '29'), ('Karnataka', '29'));
  });

  test('the site state is saved, queued for sync and read back from the server row', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    await db.projectDao.create(ProjectsCompanion.insert(id: 'p1', companyId: 'c1', name: 'Tower'));
    await db.projectDao.setSiteState('p1', '29');
    final p = (await db.projectDao.forCompany('c1')).single;
    expect(p.siteState, '29');
    final json = projectToSupabaseJson(p);
    expect(json['site_state'], '29');
    expect(projectFromSupabaseJson({...json, 'created_at': null}).siteState, const Value('29'));
    final outbox = await db.syncOutboxDao.pending();
    expect(outbox.where((o) => o.targetTable == 'projects').map((o) => jsonDecode(o.payload)['site_state']), contains('29'));
    await db.projectDao.setSiteState('p1', null);
    expect((await db.projectDao.forCompany('c1')).single.siteState, isNull);
    expect(() => db.projectDao.setSiteState('p1', '98'), throwsArgumentError);
  });
}
