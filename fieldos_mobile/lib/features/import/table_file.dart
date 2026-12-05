/// Reads an Excel (.xlsx) or CSV file into the plain "one row per line, tabs
/// between cells" text that the Add many boxes already understand (workers,
/// suppliers, stock). So a file and a paste go through the same checks, and
/// the person sees the rows before anything is saved.
///
/// Offline and dependency-light: an .xlsx is a zip of XML files, read with
/// `archive` and `xml` (already in the app for the Excel export).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:xml/xml.dart';

/// Biggest file read, so a wrong pick (a photo, a huge export) fails fast.
const tableFileMaxBytes = 5 * 1024 * 1024;

/// Most rows read from a file.
const tableFileMaxRows = 5000;

class TableFileError implements Exception {
  const TableFileError();
  @override
  String toString() => 'TableFileError';
}

/// Words that mark a heading row, in the languages of the app's own
/// templates. A first row with one of these and no number in it is dropped.
const _headingWords = {
  'name', 'worker', 'workers', 'role', 'trade', 'skill', 'phone', 'mobile', 'contact', 'wage', 'wages', 'rate',
  'daily wage', 'salary', 'material', 'materials', 'item', 'items', 'description', 'quantity', 'qty', 'unit',
  'uom', 'supplier', 'gstin', 'gst', 'balance', 'opening balance', 'category', 'email', 's.no', 'sno', 'sr no',
  'sl no', 'no', 'no.', 'stock', 'opening stock',
};

/// Opens the picker; null when the person cancels. Throws [TableFileError]
/// for a file that is not Excel or CSV or cannot be read.
Future<String?> pickTableAsText() async {
  final picked = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['xlsx', 'csv', 'tsv', 'txt']);
  final path = picked?.path;
  if (picked == null || path == null) return null;
  final file = File(path);
  if (await file.length() > tableFileMaxBytes) throw const TableFileError();
  return tableToText(await file.readAsBytes(), picked.name);
}

/// Text for the Add many box from the bytes of a file called [fileName].
String tableToText(Uint8List bytes, String fileName) {
  try {
    final lower = fileName.toLowerCase();
    final rows = lower.endsWith('.xlsx') || _looksLikeZip(bytes) ? _xlsxRows(bytes) : _csvRows(_decode(bytes));
    return rowsToText(rows);
  } on TableFileError {
    rethrow;
  } catch (_) {
    throw const TableFileError();
  }
}

bool _looksLikeZip(Uint8List b) => b.length > 4 && b[0] == 0x50 && b[1] == 0x4B;

String _decode(Uint8List bytes) {
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) b = b.sublist(3);
  return utf8.decode(b, allowMalformed: true);
}

/// Rows of cells to Add-many text: heading row dropped, empty rows dropped,
/// thousand separators and stray commas taken out of cells (the Add many
/// parsers split on commas).
String rowsToText(List<List<String>> rows) {
  final cleaned = [
    for (final r in rows.take(tableFileMaxRows + 1))
      [for (final c in r) _cell(c)]
  ].where((r) => r.any((c) => c.isNotEmpty)).toList();
  if (cleaned.isNotEmpty && _isHeading(cleaned.first)) cleaned.removeAt(0);
  if (cleaned.length > tableFileMaxRows) throw const TableFileError();
  return cleaned.map((r) {
    var end = r.length;
    while (end > 0 && r[end - 1].isEmpty) {
      end--;
    }
    return r.sublist(0, end).join('\t');
  }).join('\n');
}

final _thousands = RegExp(r'^[-+]?\d{1,3}(,\d{2,3})+(\.\d+)?$');

String _cell(String raw) {
  var c = raw.replaceAll(RegExp(r'[\t\r\n]+'), ' ').trim();
  if (_thousands.hasMatch(c)) return c.replaceAll(',', '');
  return c.replaceAll(RegExp(r'[,;]'), ' ').replaceAll(RegExp(r' {2,}'), ' ').trim();
}

bool _isHeading(List<String> row) {
  final cells = row.where((c) => c.isNotEmpty).toList();
  if (cells.isEmpty) return false;
  if (cells.any((c) => double.tryParse(c.replaceAll(' ', '')) != null)) return false;
  return cells.any((c) => _headingWords.contains(c.toLowerCase().replaceAll(RegExp(r'[:*]'), '').trim()));
}

// --- CSV ---

List<List<String>> _csvRows(String text) {
  final firstLine = text.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  var delimiter = ',';
  var best = -1;
  for (final d in const [',', '\t', ';']) {
    final n = d.allMatches(firstLine).length;
    if (n > best) {
      best = n;
      delimiter = d;
    }
  }
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  void endRow() {
    endCell();
    rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cell.isEmpty) {
      quoted = true;
    } else if (ch == delimiter) {
      endCell();
    } else if (ch == '\n') {
      endRow();
    } else if (ch != '\r') {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

// --- XLSX ---

List<List<String>> _xlsxRows(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  ArchiveFile? file(String name) {
    for (final f in zip.files) {
      if (f.name == name) return f;
    }
    return null;
  }

  String? read(String name) {
    final f = file(name);
    return f == null ? null : utf8.decode(f.content as List<int>, allowMalformed: true);
  }

  final shared = <String>[];
  final sst = read('xl/sharedStrings.xml');
  if (sst != null) {
    for (final si in XmlDocument.parse(sst).findAllElements('si')) {
      shared.add(si.findAllElements('t').map((t) => t.innerText).join());
    }
  }
  // The first sheet in the workbook's own order, else the lowest-numbered file.
  final names = zip.files
      .map((f) => f.name)
      .where((n) => RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(n))
      .toList()
    ..sort((a, b) => int.parse(RegExp(r'\d+').firstMatch(a.split('/').last)![0]!)
        .compareTo(int.parse(RegExp(r'\d+').firstMatch(b.split('/').last)![0]!)));
  if (names.isEmpty) throw const TableFileError();
  final sheet = XmlDocument.parse(read(names.first)!);

  final rows = <List<String>>[];
  for (final r in sheet.findAllElements('row')) {
    final cells = <int, String>{};
    var next = 0;
    for (final c in r.findElements('c')) {
      final ref = c.getAttribute('r');
      final col = ref == null ? next : _columnIndex(ref);
      next = col + 1;
      final type = c.getAttribute('t');
      String value;
      if (type == 's') {
        final idx = int.tryParse(c.getElement('v')?.innerText ?? '');
        value = idx != null && idx >= 0 && idx < shared.length ? shared[idx] : '';
      } else if (type == 'inlineStr') {
        value = c.findAllElements('t').map((t) => t.innerText).join();
      } else {
        value = c.getElement('v')?.innerText ?? '';
        // 900.0 and 1250 as stored are fine; 6.5E-2 style stays as text.
        final n = double.tryParse(value);
        if (n != null && n == n.roundToDouble() && n.abs() < 1e15) value = n.toInt().toString();
      }
      cells[col] = value;
    }
    if (cells.isEmpty) continue;
    final width = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
    rows.add([for (var i = 0; i < width; i++) cells[i] ?? '']);
  }
  return rows;
}

int _columnIndex(String ref) {
  var n = 0;
  for (final u in ref.codeUnits) {
    if (u >= 65 && u <= 90) {
      n = n * 26 + (u - 64);
    } else if (u >= 97 && u <= 122) {
      n = n * 26 + (u - 96);
    } else {
      break;
    }
  }
  return n - 1;
}
