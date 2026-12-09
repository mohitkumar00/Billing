import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:excel/excel.dart';

class BulkImportProductItem {
  final String name;
  final String? sku;
  final String? barcode;
  final String? categoryName;
  final String? subCategoryName;
  final double sellingPrice;
  final double purchasePrice;
  final double mrp;
  final double openingStock;
  final double lowStockThreshold;
  final double gstRate;
  final String unit;
  final String? hsnCode;
  final bool isService;
  final bool isTaxInclusive;

  const BulkImportProductItem({
    required this.name,
    this.sku,
    this.barcode,
    this.categoryName,
    this.subCategoryName,
    required this.sellingPrice,
    this.purchasePrice = 0,
    this.mrp = 0,
    this.openingStock = 0,
    this.lowStockThreshold = 5,
    this.gstRate = 0,
    this.unit = 'PCS',
    this.hsnCode,
    this.isService = false,
    this.isTaxInclusive = true,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'sku': sku,
        'barcode': barcode,
        'categoryName': categoryName,
        'subCategoryName': subCategoryName,
        'sellingPrice': sellingPrice,
        'purchasePrice': purchasePrice,
        'mrp': mrp,
        'openingStock': openingStock,
        'lowStockThreshold': lowStockThreshold,
        'gstRate': gstRate,
        'unit': unit,
        'hsnCode': hsnCode,
        'isService': isService,
        'isTaxInclusive': isTaxInclusive,
      };
}

abstract final class ExcelImportService {
  static List<BulkImportProductItem> parseBytes(
    Uint8List bytes,
    String fileName,
  ) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.csv')) {
      return _parseCsv(utf8.decode(bytes, allowMalformed: true));
    }
    if (lower.endsWith('.xlsx') || lower.endsWith('.xls')) {
      return _parseExcel(bytes);
    }
    throw UnsupportedError('Unsupported file format: $fileName (use .csv or .xlsx)');
  }

  static List<BulkImportProductItem> _parseCsv(String content) {
    final rows = const CsvToListConverter(eol: '\n').convert(content);
    if (rows.length < 2) return const [];
    final headers = rows.first.map((e) => e.toString().trim()).toList();
    final items = <BulkImportProductItem>[];
    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.every((c) => c.toString().trim().isEmpty)) continue;
      final item = _mapRow(headers, row.map((c) => c.toString().trim()).toList());
      if (item != null) items.add(item);
    }
    return items;
  }

  static List<BulkImportProductItem> _parseExcel(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    if (excel.tables.isEmpty) return const [];
    final sheet = excel.tables.values.first;
    if (sheet.rows.length < 2) return const [];
    final headers = sheet.rows.first
        .map((c) => (c?.value?.toString() ?? '').trim())
        .toList();
    final items = <BulkImportProductItem>[];
    for (var i = 1; i < sheet.rows.length; i++) {
      final row = sheet.rows[i]
          .map((c) => (c?.value?.toString() ?? '').trim())
          .toList();
      if (row.every((c) => c.isEmpty)) continue;
      final item = _mapRow(headers, row);
      if (item != null) items.add(item);
    }
    return items;
  }

  static BulkImportProductItem? _mapRow(
    List<String> headers,
    List<String> values,
  ) {
    String? col(List<String> aliases) {
      for (var i = 0; i < headers.length; i++) {
        final h = headers[i].toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
        for (final a in aliases) {
          if (h == a.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')) {
            return i < values.length ? values[i] : null;
          }
        }
      }
      return null;
    }

    final name = col(['Name', 'ProductName', 'ItemName'])?.trim() ?? '';
    if (name.isEmpty) return null;

    double parseNum(List<String> aliases, [double fallback = 0]) {
      final raw = col(aliases)?.replaceAll(RegExp(r'[^0-9.-]'), '') ?? '';
      return double.tryParse(raw) ?? fallback;
    }

    bool parseBool(List<String> aliases, [bool fallback = false]) {
      final raw = col(aliases)?.toLowerCase() ?? '';
      if (raw == 'true' || raw == 'yes' || raw == '1') return true;
      if (raw == 'false' || raw == 'no' || raw == '0') return false;
      return fallback;
    }

    final selling = parseNum(['SellingPrice', 'Price', 'Rate', 'SalePrice']);
    final mrp = parseNum(['MRP'], selling);
    final unit = col(['Unit', 'UOM'])?.trim();

    return BulkImportProductItem(
      name: name,
      sku: _nullIfEmpty(col(['SKU', 'SKUCode', 'Code'])),
      barcode: _nullIfEmpty(col(['Barcode', 'EAN', 'UPC'])),
      categoryName: _nullIfEmpty(col(['Category', 'CategoryName'])),
      subCategoryName: _nullIfEmpty(col(['SubCategory', 'SubCategoryName'])),
      sellingPrice: selling,
      purchasePrice: parseNum(['PurchasePrice', 'CostPrice', 'BuyPrice']),
      mrp: mrp,
      openingStock: parseNum(['OpeningStock', 'Stock', 'Qty', 'Quantity']),
      lowStockThreshold: parseNum(['LowStockThreshold', 'MinStock', 'AlertQty'], 5),
      gstRate: parseNum(['GST%', 'GST', 'TaxRate', 'Tax%']),
      unit: (unit == null || unit.isEmpty) ? 'PCS' : unit.toUpperCase(),
      hsnCode: _nullIfEmpty(col(['HSN', 'HSNCode', 'SAC'])),
      isService: parseBool(['IsService', 'Service'], false),
      isTaxInclusive: parseBool(['IsTaxInclusive', 'TaxInclusive'], true),
    );
  }

  static String? _nullIfEmpty(String? v) =>
      (v == null || v.trim().isEmpty) ? null : v.trim();
}
