/// The company's own minimum daily wage (India): kept on the phone, warns
/// when a worker's daily wage is under it, and is off until it is set.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:fieldos_mobile/core/market.dart';
import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/labour/minimum_wage.dart';

void main() {
  late AppDatabase db;
  setUp(() {
    debugSetMarket(Market.india);
    db = AppDatabase.memory();
  });
  tearDown(() async {
    debugSetMarket(Market.india);
    await db.close();
  });

  test('nothing is set until the owner types a figure', () async {
    expect(await loadMinimumDailyWage(db, 'c1'), isNull);
    expect(belowMinimumWage(400, null), isFalse);
  });

  test('a saved figure is kept per company, and empty turns it off', () async {
    await saveMinimumDailyWage(db, 'c1', 636.5);
    expect(await loadMinimumDailyWage(db, 'c1'), 636.5);
    expect(await loadMinimumDailyWage(db, 'c2'), isNull);
    await saveMinimumDailyWage(db, 'c1', null);
    expect(await loadMinimumDailyWage(db, 'c1'), isNull);
  });

  test('a silly figure is refused', () async {
    expect(() => saveMinimumDailyWage(db, 'c1', 0), throwsArgumentError);
    expect(() => saveMinimumDailyWage(db, 'c1', -5), throwsArgumentError);
    expect(() => saveMinimumDailyWage(db, 'c1', 100000), throwsArgumentError);
  });

  test('only a wage that is set and under the minimum is flagged', () {
    expect(belowMinimumWage(599, 600), isTrue);
    expect(belowMinimumWage(600, 600), isFalse);
    expect(belowMinimumWage(null, 600), isFalse);
    expect(belowMinimumWage(0, 600), isFalse);
  });

  test('other markets never ask for it', () async {
    await saveMinimumDailyWage(db, 'c1', 600);
    debugSetMarket(Market.uk);
    expect(await loadMinimumDailyWage(db, 'c1'), isNull);
  });
}
