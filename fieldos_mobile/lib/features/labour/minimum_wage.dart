/// A company's own minimum daily wage, for the India app.
///
/// Minimum wages are set by each state (and the Centre for its own sphere)
/// by trade, zone and skill, and are revised every six months with the
/// dearness allowance, so FieldOS keeps no table of them that would go
/// stale. The owner types the figure from the labour department's current
/// notification for the site's state, and FieldOS warns when a worker's
/// daily wage is under it. The Code on Wages, 2019 (section 6) bars paying
/// less than the minimum. Kept on the phone in app_settings, like the
/// overtime rate. Empty means the warning is off.
library;

import 'package:fieldos_mobile/core/market.dart';
import 'package:fieldos_mobile/data/app_database.dart';

String minimumDailyWageKey(String companyId) => 'min_daily_wage:$companyId';

/// Whether the app asks for a minimum wage at all: day wages in India.
bool get minimumWageApplies => isIndia;

/// A sensible figure: more than nothing, less than a lakh a day.
bool validMinimumWage(double v) => v > 0 && v < 100000;

Future<double?> loadMinimumDailyWage(AppDatabase db, String companyId) async {
  if (!minimumWageApplies) return null;
  final v = double.tryParse((await db.settingsDao.get(minimumDailyWageKey(companyId))) ?? '');
  return v != null && validMinimumWage(v) ? v : null;
}

/// Saves the figure; null (or empty) turns the warning off.
Future<void> saveMinimumDailyWage(AppDatabase db, String companyId, double? v) {
  if (v == null) return db.settingsDao.remove(minimumDailyWageKey(companyId));
  if (!validMinimumWage(v)) throw ArgumentError.value(v, 'v', 'more than 0 and under 1,00,000');
  return db.settingsDao.set(minimumDailyWageKey(companyId), '$v');
}

/// True when [wage] is set and under the company's [minimum].
bool belowMinimumWage(double? wage, double? minimum) =>
    wage != null && minimum != null && wage > 0 && wage < minimum;
