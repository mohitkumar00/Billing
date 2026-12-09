import 'dart:convert';
import 'dart:typed_data';
import 'package:billmate_pos/core/utils/excel_import_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ExcelImportService parses CSV with header aliases', () {
    const csv = 'ItemName,Rate,OpeningStock,GST%,Unit,Barcode\n'
        'Tata Salt 1kg,28,50,0,PCS,890123456\n'
        'Amul Butter 500g,275,20,12,PCS,890999111\n';
    final items = ExcelImportService.parseBytes(
      Uint8List.fromList(utf8.encode(csv)),
      'products.csv',
    );
    expect(items.length, 2);
    expect(items[0].name, 'Tata Salt 1kg');
    expect(items[0].sellingPrice, 28);
    expect(items[0].barcode, '890123456');
    expect(items[1].gstRate, 12);
  });
}
