using System.Collections.ObjectModel;
using BillMate.Application.Features.Parties;
using BillMate.Application.Features.Products;
using BillMate.ClientCore.Api;
using BillMate.ClientCore.Services;
using BillMate.Domain.Enums;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using Refit;

namespace BillMate.ClientCore.ViewModels;

public sealed partial class PurchasesViewModel : StatefulViewModelBase
{
    private readonly IBillMateApi _api;
    private readonly ClientSessionState _session;
    private readonly IPdfViewerService? _pdfViewer;

    public ObservableCollection<SupplierDto> Suppliers { get; } = [];
    public ObservableCollection<PurchaseOrderDto> PurchaseOrders { get; } = [];
    public ObservableCollection<ProductDto> AvailableProducts { get; } = [];
    public ObservableCollection<PoDraftLine> DraftLines { get; } = [];
    public ObservableCollection<UnmatchedScannedLine> UnmatchedLines { get; } = [];

    public bool HasUnmatchedLines => UnmatchedLines.Count > 0;
    public bool HasDraftBillFile => !string.IsNullOrWhiteSpace(DraftBillFilePath);

    public IReadOnlyList<PaymentMode> PaymentModes { get; } =
        [PaymentMode.Cash, PaymentMode.Upi, PaymentMode.BankTransfer, PaymentMode.Card, PaymentMode.Cheque];

    [ObservableProperty]
    private SupplierDto? _selectedSupplier;

    [ObservableProperty]
    private PurchasePaymentStatus? _paymentFilter;

    [ObservableProperty]
    private bool _isCreatePoModalOpen;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsEditingPo))]
    [NotifyPropertyChangedFor(nameof(PoModalTitle))]
    [NotifyPropertyChangedFor(nameof(PoModalSubmitText))]
    private Guid? _editingPoId;

    public bool IsEditingPo => EditingPoId.HasValue;
    public string PoModalTitle => IsEditingPo ? "Edit Purchase Order / Bill" : "New Purchase Order / Bill";
    public string PoModalSubmitText => IsEditingPo ? "Update PO" : "Create PO";

    [ObservableProperty]
    private bool _isReceiveModalOpen;

    [ObservableProperty]
    private PurchaseOrderDto? _receivingPo;

    [ObservableProperty]
    private string _supplierInvoiceNo = string.Empty;

    [ObservableProperty]
    private PaymentMode _receivePaymentMode = PaymentMode.Cash;

    [ObservableProperty]
    private decimal _receivePaidAmount;

    [ObservableProperty]
    private string _receivePaymentReference = string.Empty;

    // Draft PO line inputs
    [ObservableProperty]
    private ProductDto? _draftProduct;

    [ObservableProperty]
    private decimal _draftQty = 1m;

    [ObservableProperty]
    private decimal _draftUnitCost;

    [ObservableProperty]
    private decimal _draftTaxAmount;

    [ObservableProperty]
    private string _draftNotes = string.Empty;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasDraftBillFile))]
    private string? _draftBillFilePath;

    [ObservableProperty]
    private string? _draftBillFileName;

    [ObservableProperty]
    private string? _scanStatusMessage;

    [ObservableProperty]
    private bool _isAddSupplierOpen;

    [ObservableProperty]
    private string _newSupplierName = string.Empty;

    [ObservableProperty]
    private string _newSupplierPhone = string.Empty;

    [ObservableProperty]
    private string? _newSupplierGstin;

    public decimal DraftGrandTotal => DraftLines.Sum(l => (l.Qty * l.UnitCost) + l.TaxAmount);

    public PurchasesViewModel(IBillMateApi api, ClientSessionState session, IPdfViewerService? pdfViewer = null)
    {
        _api = api;
        _session = session;
        _pdfViewer = pdfViewer;
    }

    [RelayCommand]
    public async Task ViewPoBillAsync(PurchaseOrderDto po, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(po.BillDocumentPath))
            return;

        await SafeExecuteAsync(async () =>
        {
            var resp = await _api.GetPoBillDocumentAsync(po.Id, ct);
            resp.EnsureSuccessStatusCode();
            var bytes = await resp.Content.ReadAsByteArrayAsync(ct);

            var ext = Path.GetExtension(po.BillDocumentPath);
            if (string.IsNullOrWhiteSpace(ext)) ext = ".pdf";
            var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "BillMate", "Purchases", "Bills");
            Directory.CreateDirectory(dir);
            var fullPath = Path.Combine(dir, $"{po.PoNumber}{ext}");
            await File.WriteAllBytesAsync(fullPath, bytes, ct);

            if (_pdfViewer is not null)
                await _pdfViewer.OpenPdfAsync(new PdfDocumentRequest(fullPath, $"Vendor Bill — {po.PoNumber}"), ct);
            else
                ToastMessage = $"Bill saved at {fullPath}";
        });
    }

    public string GetBillDocumentUrl(Guid purchaseOrderId) =>
        $"{_session.ServerBaseUrl.TrimEnd('/')}/api/v1/purchase-orders/{purchaseOrderId}/bill-document";

    [RelayCommand]
    public async Task ScanAttachedBillAsync(CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(DraftBillFilePath) || !File.Exists(DraftBillFilePath))
        {
            ErrorMessage = "Choose a bill PDF or image first.";
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            await using var stream = File.OpenRead(DraftBillFilePath);
            var ext = Path.GetExtension(DraftBillFilePath).ToLowerInvariant();
            var mime = ext switch
            {
                ".pdf" => "application/pdf",
                ".png" => "image/png",
                ".webp" => "image/webp",
                _ => "image/jpeg"
            };
            var part = new StreamPart(stream, Path.GetFileName(DraftBillFilePath), mime);
            var scanned = await _api.ScanPurchaseBillAsync(part, ct);

            if (scanned.MatchedSupplierId.HasValue)
            {
                var vendor = Suppliers.FirstOrDefault(s => s.Id == scanned.MatchedSupplierId.Value);
                if (vendor is not null) SelectedSupplier = vendor;
            }

            if (!string.IsNullOrWhiteSpace(scanned.SupplierInvoiceNo) && string.IsNullOrWhiteSpace(DraftNotes))
                DraftNotes = $"Vendor Inv: {scanned.SupplierInvoiceNo}";

            UnmatchedLines.Clear();
            var matchedCount = 0;
            foreach (var item in scanned.Items)
            {
                if (item.IsMatched && item.MatchedProductId.HasValue)
                {
                    DraftLines.Add(new PoDraftLine(
                        item.MatchedProductId.Value,
                        item.MatchedProductName ?? item.ExtractedName,
                        item.Quantity,
                        item.UnitCost,
                        item.TaxAmount));
                    matchedCount++;
                }
                else
                {
                    UnmatchedLines.Add(new UnmatchedScannedLine(
                        item.ExtractedName,
                        item.ExtractedSkuOrCode,
                        item.Quantity,
                        item.UnitCost,
                        item.TaxAmount));
                }
            }

            OnPropertyChanged(nameof(DraftGrandTotal));
            OnPropertyChanged(nameof(HasUnmatchedLines));
            ScanStatusMessage = $"Scanned via {scanned.EngineUsed}: {matchedCount} matched, {UnmatchedLines.Count} unmatched.";
        });
    }

    [RelayCommand]
    public void MapUnmatchedLine(UnmatchedScannedLine line)
    {
        if (line.SelectedProduct is null) return;
        DraftLines.Add(new PoDraftLine(
            line.SelectedProduct.Id,
            line.SelectedProduct.Name,
            line.Quantity,
            line.UnitCost,
            line.TaxAmount));
        UnmatchedLines.Remove(line);
        OnPropertyChanged(nameof(DraftGrandTotal));
        OnPropertyChanged(nameof(HasUnmatchedLines));
    }

    [RelayCommand]
    public async Task QuickCreateProductFromLineAsync(UnmatchedScannedLine line, CancellationToken ct = default)
    {
        var defaultSlabId = AvailableProducts.FirstOrDefault()?.TaxSlabId
            ?? Guid.Parse("de966963-150e-4888-9449-6e2cddfb88bc");

        await SafeExecuteAsync(async () =>
        {
            var sku = string.IsNullOrWhiteSpace(line.ExtractedSkuOrCode)
                ? $"SKU-{DateTime.UtcNow:MMddHHmmss}"
                : line.ExtractedSkuOrCode.Trim().ToUpperInvariant();

            var created = await _api.CreateProductAsync(new CreateProductCommand(
                TaxSlabId: defaultSlabId,
                Sku: sku,
                Name: line.ExtractedName,
                SellingPrice: Math.Round(line.UnitCost * 1.2m, 2),
                PurchasePrice: line.UnitCost,
                OpeningStock: 0m), ct);

            AvailableProducts.Add(created);
            DraftLines.Add(new PoDraftLine(created.Id, created.Name, line.Quantity, line.UnitCost, line.TaxAmount));
            UnmatchedLines.Remove(line);
            OnPropertyChanged(nameof(DraftGrandTotal));
            OnPropertyChanged(nameof(HasUnmatchedLines));
            ToastMessage = $"Created '{created.Name}' and added to PO.";
        });
    }

    [RelayCommand]
    public void DismissUnmatchedLine(UnmatchedScannedLine line)
    {
        UnmatchedLines.Remove(line);
        OnPropertyChanged(nameof(HasUnmatchedLines));
    }

    [RelayCommand]
    public async Task LoadAsync(CancellationToken ct = default)
    {
        await SafeExecuteAsync(async () =>
        {
            var suppliers = await _api.GetSuppliersAsync(ct: ct);
            Suppliers.Clear();
            foreach (var s in suppliers) Suppliers.Add(s);
            if (SelectedSupplier is null && Suppliers.Count > 0)
                SelectedSupplier = Suppliers[0];

            var products = await _api.SearchProductsAsync(limit: 200, ct: ct);
            AvailableProducts.Clear();
            foreach (var p in products) AvailableProducts.Add(p);

            var pos = await _api.GetPurchaseOrdersAsync(paymentStatus: PaymentFilter, ct: ct);
            PurchaseOrders.Clear();
            foreach (var po in pos) PurchaseOrders.Add(po);
            IsEmpty = PurchaseOrders.Count == 0;
        });
    }

    [RelayCommand]
    public void AddDraftLine()
    {
        if (DraftProduct is null || DraftQty <= 0m) return;
        DraftLines.Add(new PoDraftLine(DraftProduct.Id, DraftProduct.Name, DraftQty, DraftUnitCost, DraftTaxAmount));
        OnPropertyChanged(nameof(DraftGrandTotal));
        DraftQty = 1m;
        DraftUnitCost = 0m;
        DraftTaxAmount = 0m;
    }

    [RelayCommand]
    public void RemoveDraftLine(PoDraftLine line)
    {
        DraftLines.Remove(line);
        OnPropertyChanged(nameof(DraftGrandTotal));
    }

    public void OpenNewPoModal()
    {
        EditingPoId = null;
        DraftLines.Clear();
        UnmatchedLines.Clear();
        DraftNotes = string.Empty;
        DraftBillFilePath = null;
        DraftBillFileName = null;
        ScanStatusMessage = null;
        OnPropertyChanged(nameof(DraftGrandTotal));
        OnPropertyChanged(nameof(HasUnmatchedLines));
        IsCreatePoModalOpen = true;
    }

    [RelayCommand]
    public void OpenEditPoModal(PurchaseOrderDto po)
    {
        if (!po.CanEdit) return;
        EditingPoId = po.Id;
        SelectedSupplier = Suppliers.FirstOrDefault(s => s.Id == po.SupplierId) ?? SelectedSupplier;
        DraftNotes = po.Notes ?? string.Empty;
        DraftBillFilePath = null;
        DraftBillFileName = null;
        ScanStatusMessage = null;
        UnmatchedLines.Clear();
        DraftLines.Clear();
        foreach (var item in po.Items)
        {
            DraftLines.Add(new PoDraftLine(item.ProductId, item.ProductName, item.OrderedQty, item.UnitCost, item.TaxAmount));
        }
        OnPropertyChanged(nameof(DraftGrandTotal));
        OnPropertyChanged(nameof(HasUnmatchedLines));
        IsCreatePoModalOpen = true;
    }

    [RelayCommand]
    public async Task CancelPurchaseOrderAsync(PurchaseOrderDto po, CancellationToken ct = default)
    {
        if (!po.CanCancel) return;
        await SafeExecuteAsync(async () =>
        {
            await _api.CancelPurchaseOrderAsync(po.Id, new CancelPoBody("Cancelled from Purchases"), ct);
            ToastMessage = $"Purchase Order {po.PoNumber} cancelled.";
            await LoadAsync(ct);
        });
    }

    [RelayCommand]
    public async Task CreatePurchaseOrderAsync(CancellationToken ct = default)
    {
        if (SelectedSupplier is null || DraftLines.Count == 0)
        {
            ErrorMessage = "Select a vendor and add at least one item.";
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            var items = DraftLines.Select(l => new PoLineInput(l.ProductId, l.Qty, l.UnitCost, l.TaxAmount)).ToArray();
            Guid poId;
            if (EditingPoId.HasValue)
            {
                var updated = await _api.UpdatePurchaseOrderAsync(EditingPoId.Value, new UpdatePoBody(SelectedSupplier.Id, items, DraftNotes), ct);
                poId = updated.Id;
            }
            else
            {
                var created = await _api.CreatePurchaseOrderAsync(new CreatePurchaseOrderCommand(SelectedSupplier.Id, items, DraftNotes), ct);
                poId = created.Id;
            }

            if (!string.IsNullOrWhiteSpace(DraftBillFilePath) && File.Exists(DraftBillFilePath))
            {
                await using var stream = File.OpenRead(DraftBillFilePath);
                var ext = Path.GetExtension(DraftBillFilePath).ToLowerInvariant();
                var mime = ext switch
                {
                    ".pdf" => "application/pdf",
                    ".png" => "image/png",
                    ".webp" => "image/webp",
                    _ => "image/jpeg"
                };
                var part = new StreamPart(stream, Path.GetFileName(DraftBillFilePath), mime);
                await _api.UploadPoBillDocumentAsync(poId, part, ct);
            }

            var wasEdit = EditingPoId.HasValue;
            EditingPoId = null;
            DraftLines.Clear();
            DraftNotes = string.Empty;
            DraftBillFilePath = null;
            DraftBillFileName = null;
            OnPropertyChanged(nameof(DraftGrandTotal));
            IsCreatePoModalOpen = false;
            ToastMessage = wasEdit ? "Purchase Order updated." : "Purchase Order created.";
            await LoadAsync(ct);
        });
    }

    [RelayCommand]
    public void OpenReceiveModal(PurchaseOrderDto po)
    {
        ReceivingPo = po;
        SupplierInvoiceNo = po.SupplierInvoiceNo ?? string.Empty;
        ReceivePaidAmount = po.GrandTotal; // Default to full payment; user can edit for partial or 0 for credit
        ReceivePaymentReference = string.Empty;
        IsReceiveModalOpen = true;
    }

    [RelayCommand]
    public async Task ConfirmReceivePoAsync(CancellationToken ct = default)
    {
        if (ReceivingPo is null) return;
        await SafeExecuteAsync(async () =>
        {
            await _api.ReceivePurchaseOrderAsync(
                ReceivingPo.Id,
                new ReceivePoBody(SupplierInvoiceNo, ReceivePaymentMode, ReceivePaidAmount, ReceivePaymentReference),
                ct);
            IsReceiveModalOpen = false;
            ToastMessage = $"Received {ReceivingPo.PoNumber} (Paid ₹{ReceivePaidAmount:N2}).";
            await LoadAsync(ct);
        });
    }

    [RelayCommand]
    public async Task CreateSupplierAsync(CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(NewSupplierName) || string.IsNullOrWhiteSpace(NewSupplierPhone))
        {
            ErrorMessage = "Vendor name and phone are required.";
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            var created = await _api.CreateSupplierAsync(new CreateSupplierCommand(NewSupplierName.Trim(), NewSupplierPhone.Trim(), Gstin: NewSupplierGstin), ct);
            Suppliers.Add(created);
            SelectedSupplier = created;
            NewSupplierName = string.Empty;
            NewSupplierPhone = string.Empty;
            NewSupplierGstin = null;
            IsAddSupplierOpen = false;
            ToastMessage = $"Added vendor '{created.Name}'.";
        });
    }
}

public sealed record PoDraftLine(Guid ProductId, string ProductName, decimal Qty, decimal UnitCost, decimal TaxAmount)
{
    public decimal LineTotal => (Qty * UnitCost) + TaxAmount;
}

public sealed partial class UnmatchedScannedLine : ObservableObject
{
    public string ExtractedName { get; }
    public string? ExtractedSkuOrCode { get; }
    public decimal Quantity { get; }
    public decimal UnitCost { get; }
    public decimal TaxAmount { get; }

    [ObservableProperty]
    private ProductDto? _selectedProduct;

    public UnmatchedScannedLine(string extractedName, string? skuOrCode, decimal quantity, decimal unitCost, decimal taxAmount)
    {
        ExtractedName = extractedName;
        ExtractedSkuOrCode = skuOrCode;
        Quantity = quantity;
        UnitCost = unitCost;
        TaxAmount = taxAmount;
    }
}
