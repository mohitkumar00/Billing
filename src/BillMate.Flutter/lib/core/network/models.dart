class AuthResponseDto {
  final String accessToken;
  final String refreshToken;
  final String expiresAt;
  final String userId;
  final String fullName;
  final String role;
  final String businessId;
  final String shopCode;
  final String businessName;
  final String? upiVpa;
  final String? stateCode;
  final bool isCompositionScheme;

  const AuthResponseDto({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.userId,
    required this.fullName,
    required this.role,
    required this.businessId,
    required this.shopCode,
    required this.businessName,
    this.upiVpa,
    this.stateCode,
    this.isCompositionScheme = false,
  });

  factory AuthResponseDto.fromJson(Map<String, dynamic> j) => AuthResponseDto(
        accessToken: j['accessToken'] as String? ?? '',
        refreshToken: j['refreshToken'] as String? ?? '',
        expiresAt: j['expiresAt']?.toString() ?? '',
        userId: (j['userId'] ?? '').toString(),
        fullName: j['fullName'] as String? ?? 'Cashier',
        role: (j['roleName'] ?? j['role'])?.toString() ?? 'Cashier',
        businessId: (j['businessId'] ?? '').toString(),
        shopCode: j['shopCode'] as String? ?? '',
        businessName: j['businessName'] as String? ?? 'BillMate Shop',
        upiVpa: j['upiVpa'] as String?,
        stateCode: j['stateCode'] as String?,
        isCompositionScheme: j['isCompositionScheme'] as bool? ?? false,
      );
}

class ShopUserDto {
  final String id;
  final String fullName;
  final String email;
  final String role;
  final bool isActive;

  const ShopUserDto({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    this.isActive = true,
  });

  factory ShopUserDto.fromJson(Map<String, dynamic> j) => ShopUserDto(
        id: (j['id'] ?? '').toString(),
        fullName: j['fullName'] as String? ?? '',
        email: j['email'] as String? ?? '',
        role: (j['roleName'] ?? j['role'])?.toString() ?? 'Cashier',
        isActive: j['isActive'] as bool? ?? true,
      );
}

class CategoryDto {
  final String id;
  final String name;
  final String? parentCategoryId;
  final int productCount;
  final List<CategoryDto> children;

  const CategoryDto({
    required this.id,
    required this.name,
    this.parentCategoryId,
    this.productCount = 0,
    this.children = const [],
  });

  factory CategoryDto.fromJson(Map<String, dynamic> j) => CategoryDto(
        id: (j['id'] ?? '').toString(),
        name: j['name'] as String? ?? '',
        parentCategoryId: (j['parentId'] ?? j['parentCategoryId'])?.toString(),
        productCount: (j['productCount'] as num?)?.toInt() ?? 0,
        children: (j['children'] as List<dynamic>? ?? const [])
            .map((e) => CategoryDto.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class TaxSlabDto {
  final String id;
  final String name;
  final double rate;
  final bool isDefault;

  const TaxSlabDto({
    required this.id,
    required this.name,
    required this.rate,
    this.isDefault = false,
  });

  factory TaxSlabDto.fromJson(Map<String, dynamic> j) => TaxSlabDto(
        id: (j['id'] ?? '').toString(),
        name: j['name'] as String? ?? 'GST 0%',
        rate: ((j['totalRate'] ?? j['rate']) as num?)?.toDouble() ?? 0,
        isDefault: j['isDefault'] as bool? ?? false,
      );
}

class ProductDto {
  final String id;
  final String name;
  final String sku;
  final String? barcode;
  final String? categoryId;
  final String? categoryName;
  final String? parentCategoryName;
  final double sellingPrice;
  final double purchasePrice;
  final double mrp;
  final double currentStock;
  final double lowStockThreshold;
  final double gstRate;
  final String unit;
  final String? hsnCode;
  final bool isTaxInclusive;
  final bool isService;

  const ProductDto({
    required this.id,
    required this.name,
    this.sku = '',
    this.barcode,
    this.categoryId,
    this.categoryName,
    this.parentCategoryName,
    required this.sellingPrice,
    this.purchasePrice = 0,
    this.mrp = 0,
    this.currentStock = 0,
    this.lowStockThreshold = 5,
    this.gstRate = 0,
    this.unit = 'PCS',
    this.hsnCode,
    this.isTaxInclusive = true,
    this.isService = false,
  });

  bool get isOutOfStock => !isService && currentStock <= 0;
  bool get isLowStock => !isService && currentStock > 0 && currentStock <= lowStockThreshold;

  factory ProductDto.fromJson(Map<String, dynamic> j) => ProductDto(
        id: (j['id'] ?? '').toString(),
        name: j['name'] as String? ?? '',
        sku: j['sku'] as String? ?? '',
        barcode: j['barcode'] as String?,
        categoryId: j['categoryId']?.toString(),
        categoryName: j['categoryName'] as String?,
        parentCategoryName: j['parentCategoryName'] as String?,
        sellingPrice: (j['sellingPrice'] as num?)?.toDouble() ?? 0,
        purchasePrice: (j['purchasePrice'] as num?)?.toDouble() ?? 0,
        mrp: (j['mrp'] as num?)?.toDouble() ?? 0,
        currentStock: (j['currentStock'] as num?)?.toDouble() ?? 0,
        lowStockThreshold: (j['lowStockThreshold'] as num?)?.toDouble() ?? 5,
        gstRate: (j['gstRate'] as num?)?.toDouble() ?? 0,
        unit: j['unit'] as String? ?? 'PCS',
        hsnCode: j['hsnCode'] as String?,
        isTaxInclusive: j['isTaxInclusive'] as bool? ?? true,
        isService: j['isService'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sku': sku,
        'barcode': barcode,
        'categoryId': categoryId,
        'categoryName': categoryName,
        'sellingPrice': sellingPrice,
        'purchasePrice': purchasePrice,
        'mrp': mrp,
        'currentStock': currentStock,
        'lowStockThreshold': lowStockThreshold,
        'gstRate': gstRate,
        'unit': unit,
        'hsnCode': hsnCode,
        'isTaxInclusive': isTaxInclusive,
        'isService': isService,
      };
}

class InvoiceSummaryDto {
  final String id;
  final String invoiceNumber;
  final String? customerName;
  final String? customerPhone;
  final String status;
  final String invoiceType;
  final String? paymentMode;
  final double grandTotal;
  final double paidAmount;
  final double balanceDue;
  final DateTime issuedAt;

  const InvoiceSummaryDto({
    required this.id,
    required this.invoiceNumber,
    this.customerName,
    this.customerPhone,
    required this.status,
    this.invoiceType = 'TaxInvoice',
    this.paymentMode,
    required this.grandTotal,
    this.paidAmount = 0,
    this.balanceDue = 0,
    required this.issuedAt,
  });

  factory InvoiceSummaryDto.fromJson(Map<String, dynamic> j) => InvoiceSummaryDto(
        id: (j['id'] ?? '').toString(),
        invoiceNumber: j['invoiceNumber'] as String? ?? '',
        customerName: j['customerName'] as String?,
        customerPhone: j['customerPhone'] as String?,
        status: j['status']?.toString() ?? 'Paid',
        invoiceType: j['invoiceType']?.toString() ?? 'TaxInvoice',
        paymentMode: j['paymentMode']?.toString(),
        grandTotal: (j['grandTotal'] as num?)?.toDouble() ?? 0,
        paidAmount: ((j['amountPaid'] ?? j['paidAmount']) as num?)?.toDouble() ?? 0,
        balanceDue: ((j['amountDue'] ?? j['balanceDue']) as num?)?.toDouble() ?? 0,
        issuedAt: DateTime.tryParse(
              (j['invoiceDate'] ?? j['issuedAt'] ?? '').toString(),
            ) ??
            DateTime.now(),
      );
}

class InvoiceLineDto {
  final String productId;
  final String productName;
  final double quantity;
  final double unitPrice;
  final double discountAmount;
  final double gstRate;
  final double taxAmount;
  final double lineTotal;

  const InvoiceLineDto({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    this.discountAmount = 0,
    this.gstRate = 0,
    this.taxAmount = 0,
    required this.lineTotal,
  });

  factory InvoiceLineDto.fromJson(Map<String, dynamic> j) => InvoiceLineDto(
        productId: (j['productId'] ?? '').toString(),
        productName: (j['itemName'] ?? j['productName'] ?? '') as String,
        quantity: (j['quantity'] as num?)?.toDouble() ?? 1,
        unitPrice: (j['unitPrice'] as num?)?.toDouble() ?? 0,
        discountAmount: (j['discountAmount'] as num?)?.toDouble() ?? 0,
        gstRate: (j['gstRate'] as num?)?.toDouble() ?? 0,
        taxAmount: (j['taxAmount'] as num?)?.toDouble() ?? 0,
        lineTotal: (j['lineTotal'] as num?)?.toDouble() ?? 0,
      );
}

class InvoiceDto {
  final String id;
  final String invoiceNumber;
  final String? customerId;
  final String? customerName;
  final String? customerPhone;
  final String status;
  final String invoiceType;
  final double subtotal;
  final double totalTax;
  final double totalDiscount;
  final double grandTotal;
  final double paidAmount;
  final double balanceDue;
  final DateTime issuedAt;
  final String? notes;
  final List<InvoiceLineDto> items;

  const InvoiceDto({
    required this.id,
    required this.invoiceNumber,
    this.customerId,
    this.customerName,
    this.customerPhone,
    required this.status,
    this.invoiceType = 'TaxInvoice',
    this.subtotal = 0,
    this.totalTax = 0,
    this.totalDiscount = 0,
    required this.grandTotal,
    this.paidAmount = 0,
    this.balanceDue = 0,
    required this.issuedAt,
    this.notes,
    this.items = const [],
  });

  factory InvoiceDto.fromJson(Map<String, dynamic> j) => InvoiceDto(
        id: (j['id'] ?? '').toString(),
        invoiceNumber: j['invoiceNumber'] as String? ?? '',
        customerId: j['customerId']?.toString(),
        customerName: j['customerName'] as String?,
        customerPhone: j['customerPhone'] as String?,
        status: j['status']?.toString() ?? 'Paid',
        invoiceType: j['invoiceType']?.toString() ?? 'TaxInvoice',
        subtotal: (j['subtotal'] as num?)?.toDouble() ?? 0,
        totalTax: (j['totalTax'] as num?)?.toDouble() ?? 0,
        totalDiscount: (j['totalDiscount'] as num?)?.toDouble() ?? 0,
        grandTotal: (j['grandTotal'] as num?)?.toDouble() ?? 0,
        paidAmount: ((j['amountPaid'] ?? j['paidAmount']) as num?)?.toDouble() ?? 0,
        balanceDue: ((j['amountDue'] ?? j['balanceDue']) as num?)?.toDouble() ?? 0,
        issuedAt: DateTime.tryParse(
              (j['invoiceDate'] ?? j['issuedAt'] ?? '').toString(),
            ) ??
            DateTime.now(),
        notes: j['notes'] as String?,
        items: (j['items'] as List<dynamic>? ?? const [])
            .map((e) => InvoiceLineDto.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class CustomerDto {
  final String id;
  final String name;
  final String? phone;
  final String? gstin;
  final double outstandingBalance;
  final double creditLimit;

  const CustomerDto({
    required this.id,
    required this.name,
    this.phone,
    this.gstin,
    this.outstandingBalance = 0,
    this.creditLimit = 0,
  });

  factory CustomerDto.fromJson(Map<String, dynamic> j) => CustomerDto(
        id: (j['id'] ?? '').toString(),
        name: j['name'] as String? ?? '',
        phone: j['phone'] as String?,
        gstin: j['gstin'] as String?,
        outstandingBalance: (j['outstandingBalance'] as num?)?.toDouble() ?? 0,
        creditLimit: (j['creditLimit'] as num?)?.toDouble() ?? 0,
      );
}

class SupplierDto {
  final String id;
  final String name;
  final String? phone;
  final String? gstin;
  final double outstandingPayable;

  const SupplierDto({
    required this.id,
    required this.name,
    this.phone,
    this.gstin,
    this.outstandingPayable = 0,
  });

  factory SupplierDto.fromJson(Map<String, dynamic> j) => SupplierDto(
        id: (j['id'] ?? '').toString(),
        name: j['name'] as String? ?? '',
        phone: j['phone'] as String?,
        gstin: j['gstin'] as String?,
        outstandingPayable: (j['outstandingPayable'] as num?)?.toDouble() ?? 0,
      );
}

class PurchaseOrderDto {
  final String id;
  final String poNumber;
  final String supplierId;
  final String supplierName;
  final String status;
  final String paymentStatus;
  final double totalAmount;
  final double paidAmount;
  final double balanceDue;
  final DateTime orderDate;
  final bool hasBillDocument;

  const PurchaseOrderDto({
    required this.id,
    required this.poNumber,
    required this.supplierId,
    required this.supplierName,
    required this.status,
    required this.paymentStatus,
    required this.totalAmount,
    this.paidAmount = 0,
    this.balanceDue = 0,
    required this.orderDate,
    this.hasBillDocument = false,
  });

  factory PurchaseOrderDto.fromJson(Map<String, dynamic> j) => PurchaseOrderDto(
        id: (j['id'] ?? '').toString(),
        poNumber: j['poNumber'] as String? ?? '',
        supplierId: (j['supplierId'] ?? '').toString(),
        supplierName: j['supplierName'] as String? ?? '',
        status: j['status']?.toString() ?? 'Draft',
        paymentStatus: j['paymentStatus']?.toString() ?? 'Unpaid',
        totalAmount: ((j['grandTotal'] ?? j['totalAmount']) as num?)?.toDouble() ?? 0,
        paidAmount: ((j['amountPaid'] ?? j['paidAmount']) as num?)?.toDouble() ?? 0,
        balanceDue: ((j['amountDue'] ?? j['balanceDue']) as num?)?.toDouble() ?? 0,
        orderDate: DateTime.tryParse(j['orderDate']?.toString() ?? '') ?? DateTime.now(),
        hasBillDocument: j['hasBillDocument'] as bool? ?? (j['billDocumentPath'] != null),
      );
}
