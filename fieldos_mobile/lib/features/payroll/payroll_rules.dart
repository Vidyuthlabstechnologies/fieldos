/// Monthly salaries for staff: pay for the days worked, then PF, ESI,
/// professional tax and advance recovery, to the amount paid.
///
/// The usual private-sector rules, kept to what a small builder runs:
/// - Pay is the monthly salary for the days paid: each part (basic, HRA,
///   other) times paid days over the days in the month, to the rupee.
/// - PF: 12% from the employee and 12% from the company, on the PF wage
///   earned up to Rs 15,000 (the statutory wage ceiling). Since the labour
///   codes came into force (21 November 2025), allowances above half of
///   the pay count as wages, so the PF wage is the basic or half of the
///   pay, whichever is more ([pfWageFor]).
/// - ESI: when the full monthly salary is Rs 21,000 or less, 0.75% from
///   the employee and 3.25% from the company on what was earned, each
///   rounded up to the rupee.
/// - Professional tax by the state's own slabs on what was earned
///   ([professionalTax]): Telangana, Andhra Pradesh, Karnataka, Maharashtra,
///   West Bengal, Gujarat.
/// - An advance is recovered from the pay, never more than is left of it
///   or more than is still owed.
///
/// Malaysia ([malaysiaPayroll]) runs the same screens on its own rules
/// (malaysia_contributions.dart): EPF in the PF columns, SOCSO and EIS
/// together in the ESI columns, and no professional tax.
library;

import 'dart:math' as math;

import 'package:fieldos_mobile/core/market.dart';
import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/payroll/malaysia_contributions.dart';

/// Staff salaries with EPF, SOCSO and EIS: the Malaysia app.
bool get malaysiaPayroll => currentMarket == Market.malaysia;

/// The markets whose app has the staff salaries screen.
bool get payrollShown => isIndia || malaysiaPayroll;

const pfWageCeiling = 15000.0;
const pfRate = 0.12;
const esiWageLimit = 21000.0;
const esiEmployeeRate = 0.0075;
const esiEmployerRate = 0.0325;

const ptStates = ['TS', 'AP', 'KA', 'MH', 'MHW', 'WB', 'GJ', 'none'];
const ptStateLabels = {
  'TS': 'Telangana',
  'AP': 'Andhra Pradesh',
  'KA': 'Karnataka',
  'MH': 'Maharashtra (men)',
  'MHW': 'Maharashtra (women)',
  'WB': 'West Bengal',
  'GJ': 'Gujarat',
  'none': 'No professional tax',
};

Map<String, String> get payModes => {'bank': 'Bank transfer', 'upi': market.instantPaymentName, 'cash': 'Cash', 'cheque': 'Cheque'};

String monthKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

DateTime monthStart(String key) => DateTime(int.parse(key.substring(0, 4)), int.parse(key.substring(5, 7)));

int daysInMonth(String key) {
  final s = monthStart(key);
  return DateTime(s.year, s.month + 1, 0).day;
}

String shiftMonth(String key, int by) {
  final s = monthStart(key);
  return monthKey(DateTime(s.year, s.month + by));
}

/// Professional tax for one month, by the state's own schedule (monthly
/// deduction states only; Tamil Nadu and Kerala collect half-yearly and are
/// not built). The slabs are read from the state's notified schedule:
/// - Telangana, Andhra Pradesh: up to Rs 15,000 nil, up to Rs 20,000 Rs 150,
///   above Rs 200.
/// - Karnataka (Amendment Act 2025, from 1 April 2025): Rs 25,000 and above
///   Rs 200, Rs 300 in February; below that nil.
/// - Maharashtra (Profession Tax Act 1975, Schedule I): men up to Rs 7,500
///   nil, up to Rs 10,000 Rs 175, above Rs 200 and Rs 300 in February;
///   women nil up to Rs 25,000, then the same Rs 200 and Rs 300. The staff
///   record has no gender, so the owner picks the men's or women's row.
/// - West Bengal (schedule from 1 April 2014, nil band to Rs 10,000 since
///   1 August 2016): above Rs 10,000 Rs 110, above Rs 15,000 Rs 130, above
///   Rs 25,000 Rs 150, above Rs 40,000 Rs 200.
/// - Gujarat (from 1 April 2022): above Rs 12,000 Rs 200, else nil.
/// [month] is 1 to 12 (February is 2); without it the ordinary month applies.
double professionalTax(String state, double grossEarned, {int? month}) {
  final feb = month == 2;
  final g = grossEarned;
  switch (state) {
    case 'TS':
    case 'AP':
      if (g <= 15000) return 0;
      return g <= 20000 ? 150 : 200;
    case 'KA':
      if (g < 25000) return 0;
      return feb ? 300 : 200;
    case 'MH':
      if (g <= 7500) return 0;
      if (g <= 10000) return 175;
      return feb ? 300 : 200;
    case 'MHW':
      if (g <= 25000) return 0;
      return feb ? 300 : 200;
    case 'WB':
      if (g <= 10000) return 0;
      if (g <= 15000) return 110;
      if (g <= 25000) return 130;
      return g <= 40000 ? 150 : 200;
    case 'GJ':
      return g > 12000 ? 200 : 0;
  }
  return 0;
}

double fullMonthGross(StaffMember s) => s.basic + s.hra + s.otherAllowance;

/// The wage PF is worked out on. Under the Code on Wages, 2019 (section
/// 2(y)) and the Code on Social Security, 2020, what is left out of wages
/// (HRA and other allowances here) can be at most half of the pay; the
/// rest is added back. So the wage is the basic, or half of the pay when
/// that is more, up to the Rs 15,000 ceiling.
double pfWageFor({required double basic, required double gross}) =>
    math.min(math.max(basic, (gross / 2).roundToDouble()), pfWageCeiling);

class PayCalc {
  const PayCalc({
    required this.daysInMonth,
    required this.paidDays,
    required this.basic,
    required this.hra,
    required this.otherAllowance,
    required this.pfEmployee,
    required this.esiEmployee,
    required this.pt,
    required this.advanceRecovery,
    required this.otherDeduction,
    required this.pfEmployer,
    required this.esiEmployer,
  });
  final int daysInMonth;
  final double paidDays;
  final double basic;
  final double hra;
  final double otherAllowance;
  final double pfEmployee;
  final double esiEmployee;
  final double pt;
  final double advanceRecovery;
  final double otherDeduction;
  final double pfEmployer;
  final double esiEmployer;

  double get gross => basic + hra + otherAllowance;
  double get deductions => pfEmployee + esiEmployee + pt + advanceRecovery + otherDeduction;
  // To the cent: Malaysia's SOCSO and EIS have sen; India's figures are
  // whole rupees, which this leaves as they are.
  double get net => (math.max(0, gross - deductions) * 100).roundToDouble() / 100;

  /// What the month costs the company: pay plus its PF and ESI share.
  double get costToCompany => gross + pfEmployer + esiEmployer;
}

/// The month's pay for [s] with [paidDays] of [days]. [advanceWanted] is
/// what to recover this month, cut to [advanceOwed] and to what is left
/// after the other deductions.
PayCalc computePay(
  StaffMember s, {
  required int days,
  required double paidDays,
  double advanceWanted = 0,
  double advanceOwed = 0,
  double otherDeduction = 0,
  int? month,
}) {
  if (days < 28 || days > 31) throw ArgumentError('A month has 28 to 31 days.');
  final pd = paidDays.clamp(0, days).toDouble();
  final ratio = pd / days;
  final basic = (s.basic * ratio).roundToDouble();
  final hra = (s.hra * ratio).roundToDouble();
  final other = (s.otherAllowance * ratio).roundToDouble();
  final gross = basic + hra + other;

  final double pfEmp, pfEr, esiEmp, esiEr, pt;
  if (malaysiaPayroll) {
    // Staff are taken as Malaysians: the salary record has no nationality.
    final c = malaysiaContributions(gross);
    pfEmp = s.pf ? c.epfEmployee : 0.0;
    pfEr = s.pf ? c.epfEmployer : 0.0;
    esiEmp = s.esi ? MalaysiaContributions(socsoEmployee: c.socsoEmployee, eisEmployee: c.eisEmployee).employeeTotal : 0.0;
    esiEr = s.esi ? MalaysiaContributions(socsoEmployer: c.socsoEmployer, eisEmployer: c.eisEmployer).employerTotal : 0.0;
    pt = 0.0;
  } else {
    final pfWage = pfWageFor(basic: basic, gross: gross);
    pfEmp = s.pf ? (pfWage * pfRate).roundToDouble() : 0.0;
    pfEr = s.pf ? (pfWage * pfRate).roundToDouble() : 0.0;
    final esiOn = s.esi && fullMonthGross(s) <= esiWageLimit && gross > 0;
    esiEmp = esiOn ? (gross * esiEmployeeRate).ceilToDouble() : 0.0;
    esiEr = esiOn ? (gross * esiEmployerRate).ceilToDouble() : 0.0;
    pt = professionalTax(s.ptState, gross, month: month);
  }
  final otherDed = math.max(0.0, otherDeduction).roundToDouble();

  final room = (math.max(0.0, gross - pfEmp - esiEmp - pt - otherDed) * 100).roundToDouble() / 100;
  // Rounded before the cap: where room has sen (Malaysia) rounding up
  // after it would take more than is left. With India's whole rupees the
  // two orders give the same figure.
  final adv = math.min(math.min(math.max(0.0, advanceWanted), math.max(0.0, advanceOwed)).roundToDouble(), room);

  return PayCalc(
    daysInMonth: days,
    paidDays: pd,
    basic: basic,
    hra: hra,
    otherAllowance: other,
    pfEmployee: pfEmp,
    esiEmployee: esiEmp,
    pt: pt,
    advanceRecovery: adv,
    otherDeduction: otherDed,
    pfEmployer: pfEr,
    esiEmployer: esiEr,
  );
}

/// Advances given less what payslips have recovered. [exceptLineId] leaves
/// out the payslip being worked on, so editing it does not count its own
/// recovery twice.
double advanceOwed(String staffId, Iterable<StaffAdvance> advances, Iterable<PayrollLine> lines,
    {String? exceptLineId}) {
  var owed = 0.0;
  for (final a in advances) {
    if (a.staffId == staffId) owed += a.amount;
  }
  for (final l in lines) {
    if (l.staffId == staffId && l.id != exceptLineId) owed -= l.advanceRecovery;
  }
  return math.max(0, owed);
}

typedef PayrollTotals = ({
  int people,
  int paid,
  double gross,
  double net,
  double pf,
  double esi,
  double pt,
  double cost,
});

/// The month's totals. PF and ESI are both shares, what goes to the
/// government; PT is what was cut from pay.
PayrollTotals payrollTotals(Iterable<PayrollLine> lines) {
  var people = 0, paid = 0;
  var gross = 0.0, net = 0.0, pf = 0.0, esi = 0.0, pt = 0.0, cost = 0.0;
  for (final l in lines) {
    people++;
    if (l.status == 'paid') paid++;
    gross += l.gross;
    net += l.net;
    pf += l.pfEmployee + l.pfEmployer;
    esi += l.esiEmployee + l.esiEmployer;
    pt += l.pt;
    cost += l.gross + l.pfEmployer + l.esiEmployer;
  }
  return (people: people, paid: paid, gross: gross, net: net, pf: pf, esi: esi, pt: pt, cost: cost);
}

/// A Malaysian payslip's contributions, line by line: EPF from the PF
/// columns, SOCSO and EIS split out of the ESI columns.
MalaysiaContributions malaysiaLineContributions(PayrollLine l) {
  final ee = splitSocsoEis(l.gross, l.esiEmployee);
  final er = splitSocsoEis(l.gross, l.esiEmployer);
  return MalaysiaContributions(
    epfEmployee: l.pfEmployee,
    epfEmployer: l.pfEmployer,
    socsoEmployee: ee.socso,
    socsoEmployer: er.socso,
    eisEmployee: ee.eis,
    eisEmployer: er.eis,
  );
}

/// The month's EPF, SOCSO and EIS to pay over, both shares of each.
({double epf, double socso, double eis}) malaysiaDeposits(Iterable<PayrollLine> lines) {
  var epf = 0, socso = 0, eis = 0;
  for (final l in lines) {
    final c = malaysiaLineContributions(l);
    epf += ((c.epfEmployee + c.epfEmployer) * 100).round();
    socso += ((c.socsoEmployee + c.socsoEmployer) * 100).round();
    eis += ((c.eisEmployee + c.eisEmployer) * 100).round();
  }
  return (epf: epf / 100, socso: socso / 100, eis: eis / 100);
}
