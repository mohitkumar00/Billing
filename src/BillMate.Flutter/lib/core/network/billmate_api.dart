import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dio_client.dart';
import 'models.dart';

class BillMateApi {
  final Dio _dio;
  const BillMateApi(this._dio);

  // --- Auth ---
  Future<AuthResponseDto> login({
    required String email,
    required String password,
    String? shopCode,
    required String deviceId,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/auth/login',
      data: {
        'email': email,
        'password': password,
        if (shopCode != null && shopCode.isNotEmpty) 'shopCode': shopCode,
        'deviceId': deviceId,
      },
    );
    return AuthResponseDto.fromJson(res.data!);
  }

  Future<AuthResponseDto> pinLogin({
    required String userId,
    required String pin,
    required String deviceId,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/auth/login/pin',
      data: {'userId': userId, 'pin': pin, 'deviceId': deviceId},
    );
    return AuthResponseDto.fromJson(res.data!);
  }

  Future<List<ShopUserDto>> getShopUsers() async {
    final res = await _dio.get<List<dynamic>>('/api/v1/auth/users');
    return (res.data ?? const [])
        .map((e) => ShopUserDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ShopUserDto> createStaff({
    required String fullName,
    required String email,
    required String roleName,
    required String pin,
    String? phone,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/auth/users',
      data: {
        'fullName': fullName,
        'email': email,
        'roleName': roleName,
        'pin': pin,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
      },
    );
    return ShopUserDto.fromJson(res.data!);
  }

  Future<ShopUserDto> updateStaff({
    required String id,
    required String fullName,
    required String roleName,
    required bool isActive,
    String? pin,
  }) async {
    final res = await _dio.put<Map<String, dynamic>>(
      '/api/v1/auth/users/$id',
      data: {
        'fullName': fullName,
        'roleName': roleName,
        'isActive': isActive,
        if (pin != null && pin.isNotEmpty) 'pin': pin,
      },
    );
    return ShopUserDto.fromJson(res.data!);
  }

  // --- Categories & Products ---
  Future<List<CategoryDto>> getCategories() async {
    final res = await _dio.get<List<dynamic>>('/api/v1/categories');
    return (res.data ?? const [])
        .map((e) => CategoryDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<CategoryDto> createCategory({
    required String name,
    String? parentCategoryId,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/categories',
      data: {
        'name': name,
        if (parentCategoryId != null) 'parentId': parentCategoryId,
      },
    );
    return CategoryDto.fromJson(res.data!);
  }

  Future<List<TaxSlabDto>> getTaxSlabs() async {
    final res = await _dio.get<List<dynamic>>('/api/v1/products/tax-slabs');
    return (res.data ?? const [])
        .map((e) => TaxSlabDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<ProductDto>> searchProducts({
    String? q,
    int limit = 50,
    String? categoryId,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/api/v1/products/search',
      queryParameters: {
        if (q != null && q.isNotEmpty) 'q': q,
        'limit': limit,
        if (categoryId != null && categoryId.isNotEmpty) 'categoryId': categoryId,
      },
    );
    return (res.data ?? const [])
        .map((e) => ProductDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<ProductDto>> getLowStockProducts() async {
    final res = await _dio.get<List<dynamic>>('/api/v1/products/low-stock');
    return (res.data ?? const [])
        .map((e) => ProductDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ProductDto> createProduct(Map<String, dynamic> body) async {
    final res = await _dio.post<Map<String, dynamic>>('/api/v1/products', data: body);
    return ProductDto.fromJson(res.data!);
  }

  Future<ProductDto> updateProduct(String id, Map<String, dynamic> body) async {
    final res = await _dio.put<Map<String, dynamic>>('/api/v1/products/$id', data: body);
    return ProductDto.fromJson(res.data!);
  }

  Future<ProductDto> adjustStock({
    required String productId,
    required double quantityDelta,
    required String reason,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/products/$productId/stock-adjust',
      data: {'quantityDelta': quantityDelta, 'reason': reason},
    );
    return ProductDto.fromJson(res.data!);
  }

  Future<Map<String, dynamic>> bulkImportProducts(
    List<Map<String, dynamic>> items,
  ) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/products/bulk-import',
      data: {'items': items},
    );
    return res.data ?? const {};
  }

  // --- Invoices & POS ---
  Future<InvoiceDto> createInvoice(Map<String, dynamic> body) async {
    final res = await _dio.post<Map<String, dynamic>>('/api/v1/invoices', data: body);
    return InvoiceDto.fromJson(res.data!);
  }

  Future<List<InvoiceSummaryDto>> queryInvoices({
    DateTime? from,
    DateTime? to,
    String? status,
    int page = 1,
    int pageSize = 50,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/api/v1/invoices',
      queryParameters: {
        if (from != null) 'from': from.toUtc().toIso8601String(),
        if (to != null) 'to': to.toUtc().toIso8601String(),
        if (status != null && status.isNotEmpty) 'status': status,
        'page': page,
        'pageSize': pageSize,
      },
    );
    return (res.data ?? const [])
        .map((e) => InvoiceSummaryDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<InvoiceDto> getInvoiceById(String id) async {
    final res = await _dio.get<Map<String, dynamic>>('/api/v1/invoices/$id');
    return InvoiceDto.fromJson(res.data!);
  }

  Future<void> cancelInvoice(String id, String reason) async {
    await _dio.post<void>('/api/v1/invoices/$id/cancel', data: {'reason': reason});
  }

  Future<InvoiceDto> convertQuotationToInvoice(String id) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/invoices/$id/convert-to-invoice',
    );
    return InvoiceDto.fromJson(res.data!);
  }

  Future<Uint8List> getInvoicePdfBytes(
    String id, {
    String format = 'A4',
  }) async {
    final res = await _dio.get<List<int>>(
      '/api/v1/invoices/$id/pdf',
      queryParameters: {'format': format},
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(res.data ?? const []);
  }

  Future<Uint8List> getEscPosBytes(
    String id, {
    int width = 80,
    bool openDrawer = false,
  }) async {
    final res = await _dio.get<List<int>>(
      '/api/v1/invoices/$id/escpos',
      queryParameters: {'width': width, 'openDrawer': openDrawer},
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(res.data ?? const []);
  }

  // --- Customers & Suppliers (Khata) ---
  Future<List<CustomerDto>> searchCustomers({String? q, int limit = 50}) async {
    final res = await _dio.get<List<dynamic>>(
      '/api/v1/customers',
      queryParameters: {if (q != null && q.isNotEmpty) 'q': q, 'limit': limit},
    );
    return (res.data ?? const [])
        .map((e) => CustomerDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<CustomerDto> createCustomer(Map<String, dynamic> body) async {
    final res = await _dio.post<Map<String, dynamic>>('/api/v1/customers', data: body);
    return CustomerDto.fromJson(res.data!);
  }

  Future<CustomerDto> recordCustomerPayment({
    required String customerId,
    String? invoiceId,
    required String paymentMode,
    required double amount,
    String? referenceNumber,
    String? notes,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/customers/$customerId/payments',
      data: {
        if (invoiceId != null) 'invoiceId': invoiceId,
        'paymentMode': paymentMode,
        'amount': amount,
        if (referenceNumber != null) 'referenceNumber': referenceNumber,
        if (notes != null) 'notes': notes,
      },
    );
    return CustomerDto.fromJson(res.data!);
  }

  Future<List<SupplierDto>> getSuppliers({String? q}) async {
    final res = await _dio.get<List<dynamic>>(
      '/api/v1/suppliers',
      queryParameters: {if (q != null && q.isNotEmpty) 'q': q},
    );
    return (res.data ?? const [])
        .map((e) => SupplierDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<SupplierDto> createSupplier(Map<String, dynamic> body) async {
    final res = await _dio.post<Map<String, dynamic>>('/api/v1/suppliers', data: body);
    return SupplierDto.fromJson(res.data!);
  }

  Future<SupplierDto> recordSupplierPayment({
    required String supplierId,
    required String paymentMode,
    required double amount,
    String? referenceNumber,
    String? notes,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/suppliers/$supplierId/payments',
      data: {
        'paymentMode': paymentMode,
        'amount': amount,
        if (referenceNumber != null) 'referenceNumber': referenceNumber,
        if (notes != null) 'notes': notes,
      },
    );
    return SupplierDto.fromJson(res.data!);
  }

  // --- Purchase Orders ---
  Future<List<PurchaseOrderDto>> getPurchaseOrders() async {
    final res = await _dio.get<List<dynamic>>('/api/v1/purchase-orders');
    return (res.data ?? const [])
        .map((e) => PurchaseOrderDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<String> createPurchaseOrder(Map<String, dynamic> body) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/purchase-orders',
      data: body,
    );
    return (res.data?['id'] ?? '').toString();
  }

  Future<void> receivePurchaseOrder({
    required String poId,
    String? supplierInvoiceNo,
    String? paymentMode,
    double paidAmount = 0,
    String? paymentReference,
  }) async {
    await _dio.post<void>(
      '/api/v1/purchase-orders/$poId/receive',
      data: {
        if (supplierInvoiceNo != null) 'supplierInvoiceNo': supplierInvoiceNo,
        if (paymentMode != null) 'paymentMode': paymentMode,
        'paidAmount': paidAmount,
        if (paymentReference != null) 'paymentReference': paymentReference,
      },
    );
  }

  Future<Map<String, dynamic>> scanPurchaseBill(
    Uint8List bytes,
    String fileName,
  ) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: fileName),
    });
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/purchase-orders/scan-bill',
      data: form,
    );
    return res.data ?? const {};
  }

  // --- Reports & Expenses ---
  Future<Map<String, dynamic>> getSalesSummary(DateTime from, DateTime to) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/v1/reports/sales-summary',
      queryParameters: {
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      },
    );
    return res.data ?? const {};
  }

  Future<Map<String, dynamic>> getDayBook({String? date}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/v1/reports/day-book',
      queryParameters: {if (date != null) 'date': date},
    );
    return res.data ?? const {};
  }

  Future<Map<String, dynamic>> getGstr1(DateTime from, DateTime to) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/v1/reports/gstr1',
      queryParameters: {
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      },
    );
    return res.data ?? const {};
  }

  Future<Map<String, dynamic>> getGstr3b(DateTime from, DateTime to) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/v1/reports/gstr3b',
      queryParameters: {
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      },
    );
    return res.data ?? const {};
  }

  Future<List<dynamic>> getCategorySales(DateTime from, DateTime to) async {
    final res = await _dio.get<List<dynamic>>(
      '/api/v1/reports/category-sales',
      queryParameters: {
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      },
    );
    return res.data ?? const [];
  }

  Future<List<dynamic>> getDeadStock({int days = 60}) async {
    final res = await _dio.get<List<dynamic>>(
      '/api/v1/reports/dead-stock',
      queryParameters: {'days': days},
    );
    return res.data ?? const [];
  }

  Future<Map<String, dynamic>> getProfitAndLoss(DateTime from, DateTime to) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/v1/reports/profit-loss',
      queryParameters: {
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      },
    );
    return res.data ?? const {};
  }

  Future<List<dynamic>> getExpenses({DateTime? from, DateTime? to}) async {
    final res = await _dio.get<List<dynamic>>(
      '/api/v1/expenses',
      queryParameters: {
        if (from != null) 'from': from.toUtc().toIso8601String(),
        if (to != null) 'to': to.toUtc().toIso8601String(),
      },
    );
    return res.data ?? const [];
  }

  Future<List<dynamic>> getExpenseCategories() async {
    final res = await _dio.get<List<dynamic>>('/api/v1/expenses/categories');
    return res.data ?? const [];
  }

  Future<Map<String, dynamic>> createExpenseCategory({
    required String name,
    String? description,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/expenses/categories',
      data: {
        'name': name,
        if (description != null && description.isNotEmpty) 'description': description,
      },
    );
    return res.data ?? const {};
  }

  Future<void> createExpense(Map<String, dynamic> body) async {
    await _dio.post<void>('/api/v1/expenses', data: body);
  }

  // --- Backup & Sync ---
  Future<List<dynamic>> getBackupHistory() async {
    final res = await _dio.get<List<dynamic>>('/api/v1/backup/history');
    return res.data ?? const [];
  }

  Future<void> runBackup(String target) async {
    await _dio.post<void>('/api/v1/backup/run', data: {'target': target});
  }

  Future<void> restoreLocalBackup(String filePath) async {
    await _dio.post<void>(
      '/api/v1/backup/restore-local',
      data: {'backupFilePath': filePath},
    );
  }

  Future<String> getDriveAuthUrl(String redirectUri) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/v1/backup/drive/auth-url',
      queryParameters: {'redirectUri': redirectUri},
    );
    return (res.data?['url'] ?? '').toString();
  }

  Future<List<dynamic>> listDriveBackups() async {
    final res = await _dio.get<List<dynamic>>('/api/v1/backup/drive/list');
    return res.data ?? const [];
  }

  Future<void> restoreFromDrive(String fileId) async {
    await _dio.post<void>(
      '/api/v1/backup/restore',
      data: {'driveFileId': fileId},
    );
  }

  Future<Map<String, dynamic>> syncBatch({
    required String deviceId,
    required List<Map<String, dynamic>> operations,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/api/v1/sync/batch',
      data: {'deviceId': deviceId, 'operations': operations},
    );
    return res.data ?? const {};
  }
}

final billMateApiProvider = Provider<BillMateApi>((ref) {
  return BillMateApi(ref.watch(dioProvider));
});

/// Incremented whenever products or stock levels change in Inventory/Purchases/POS.
final catalogRefreshProvider = StateProvider<int>((ref) => 0);
