/// Many materials at once, for the stock already in the store when a site
/// starts on FieldOS: "Cement, 120, bag" one per line, pasted or read from an
/// Excel/CSV file (features/import/table_file.dart). The parts can come in
/// any order: the first words are the material, a number is the quantity
/// ("120 bags" works too), and the other word is the unit.
library;

import 'package:fieldos_mobile/core/format.dart';

class NewStock {
  const NewStock({required this.name, required this.quantity, this.unit});
  final String name;
  final double quantity;
  final String? unit;
}

class StockParse {
  const StockParse(this.items, this.rejected);
  final List<NewStock> items;

  /// Lines left out: no quantity, or a quantity of zero or less.
  final List<String> rejected;
}

final _qtyWithUnit = RegExp(r'^([0-9][0-9.]*)\s*([A-Za-z][A-Za-z.ऀ-෿]{0,19})$');

StockParse parseStockLines(String text) {
  final items = <NewStock>[];
  final rejected = <String>[];
  for (final raw in text.split('\n')) {
    final line = raw.trim().replaceFirst(RegExp(r'^(\d+[.)]\s+|[-•*]\s*)'), '');
    if (line.isEmpty) continue;
    final parts = line.split(RegExp(r'[,\t;]')).map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    final name = parts.first;
    double? qty;
    String? unit;
    for (final p in parts.skip(1)) {
      final plain = westernDigits(p.replaceAll(RegExp(r'\s'), ''));
      final n = double.tryParse(plain);
      if (n != null) {
        qty ??= n;
        continue;
      }
      final m = _qtyWithUnit.firstMatch(westernDigits(p));
      if (m != null && qty == null) {
        qty = double.tryParse(m[1]!);
        unit ??= m[2];
        continue;
      }
      unit ??= p;
    }
    if (name.length > 200 || double.tryParse(westernDigits(name)) != null || qty == null || qty <= 0) {
      rejected.add(parts.first);
      continue;
    }
    items.add(NewStock(name: name, quantity: qty, unit: unit != null && unit.length > 20 ? unit.substring(0, 20) : unit));
  }
  return StockParse(items, rejected);
}
