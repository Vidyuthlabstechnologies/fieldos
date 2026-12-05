/// Excel/CSV files into the Add many boxes, and the stock line parser.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:fieldos_mobile/features/export/xlsx_writer.dart';
import 'package:fieldos_mobile/features/import/table_file.dart';
import 'package:fieldos_mobile/features/procurement/stock_import.dart';
import 'package:fieldos_mobile/features/workers/worker_tools.dart';

Uint8List _csv(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  group('csv', () {
    test('headings dropped, quotes and thousand separators handled', () {
      final t = tableToText(
          _csv('﻿Name,Trade,Phone,Daily wage\n"Ramesh",Mason,9848012345,"1,250"\n"Sharma, Ravi",Helper,,600\n'), 'w.csv');
      expect(t, 'Ramesh\tMason\t9848012345\t1250\nSharma Ravi\tHelper\t\t600');
      final workers = parseWorkerLines(t);
      expect(workers.map((w) => w.name), ['Ramesh', 'Sharma Ravi']);
      expect(workers.first.dailyWage, 1250);
      expect(workers.first.phone, '9848012345');
    });

    test('semicolon and tab files, and no headings kept as data', () {
      expect(tableToText(_csv('Cement;120;bag\nSand;18;load'), 'a.csv'), 'Cement\t120\tbag\nSand\t18\tload');
      expect(tableToText(_csv('Cement\t120\tbag\n'), 'a.tsv'), 'Cement\t120\tbag');
    });

    test('blank rows go, and a name that looks like a heading word with a number stays', () {
      expect(tableToText(_csv('\n\nRate,100\n'), 'a.csv'), 'Rate\t100');
    });
  });

  group('xlsx', () {
    test('a sheet written by the exporter reads back', () {
      final bytes = buildXlsx([
        XlsxSheet('Workers', ['Name', 'Trade', 'Phone', 'Daily wage'], [
          ['Ramesh', 'Mason', '9848012345', 900],
          ['Suresh', 'Helper', null, 600.5],
        ]),
      ]);
      final t = tableToText(bytes, 'workers.xlsx');
      expect(t, 'Ramesh\tMason\t9848012345\t900\nSuresh\tHelper\t\t600.5');
    });

    test('a file that is not a spreadsheet is refused', () {
      expect(() => tableToText(Uint8List.fromList([0x50, 0x4B, 1, 2, 3, 4]), 'x.xlsx'), throwsA(isA<TableFileError>()));
    });
  });

  group('stock lines', () {
    test('name, quantity and unit in any order', () {
      final r = parseStockLines('Cement, 120, bag\nSand\t18 load\nSteel 12mm; 2.5; tonne\n3) Bricks, 5000');
      expect(r.rejected, isEmpty);
      expect(r.items.map((m) => (m.name, m.quantity, m.unit)), [
        ('Cement', 120.0, 'bag'),
        ('Sand', 18.0, 'load'),
        ('Steel 12mm', 2.5, 'tonne'),
        ('Bricks', 5000.0, null),
      ]);
    });

    test('lines without a usable quantity are reported, not added', () {
      final r = parseStockLines('Cement\nPaint, 0, litre\nBlocks, -4\nTiles, 40, box');
      expect(r.items.map((m) => m.name), ['Tiles']);
      expect(r.rejected, ['Cement', 'Paint', 'Blocks']);
    });

    test('a file with headings works end to end', () {
      final t = tableToText(_csv('Material,Qty,Unit\nCement,120,bag\n'), 'stock.csv');
      expect(parseStockLines(t).items.single.quantity, 120);
    });
  });
}
