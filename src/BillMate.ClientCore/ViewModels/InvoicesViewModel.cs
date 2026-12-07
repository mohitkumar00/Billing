using System.Collections.ObjectModel;
using BillMate.Application.Common.Interfaces;
using BillMate.Application.Features.Invoices;
using BillMate.Application.Features.Parties;
using BillMate.Application.Features.Products;
using BillMate.ClientCore.Api;
using BillMate.ClientCore.Services;
using BillMate.Domain.Enums;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;

namespace BillMate.ClientCore.ViewModels;

public sealed class InvoicesViewModel : StatefulViewModelBase
{
    private readonly IBillMateApi _api;
    private readonly ClientSessionState _session;
    private readonly IPdfViewerService? _pdfViewer;

    public ObservableCollection<InvoiceSummaryDto> Invoices { get; } = [];
    public ObservableCollection<InvoiceEditDraftLine> EditDraftLines { get; } = [];
    public ObservableCollection<ProductDto> AvailableProducts { get; } = [];
    public ObservableCollection<CustomerDto> AvailableCustomers { get; } = [];

    private InvoiceSummaryDto? _selectedInvoice;
    private InvoiceDto? _selectedInvoiceDetail;
    private DateTime _filterFromDate = DateTime.Today.AddDays(-7);
    private DateTime _filterToDate = DateTime.Today;
    private InvoiceStatus? _selectedStatusFilter;
    private string _cancelReason = string.Empty;
    private bool _isEditModalOpen;
    private CustomerDto? _editSelectedCustomer;
    private ProductDto? _editSelectedProduct;
    private decimal _editAddQty = 1m;
    private string _editNotes = string.Empty;

    public DateTime FilterFromDate
    {
        get => _filterFromDate;
        set => SetProperty(ref _filterFromDate, value);
    }

    public DateTime FilterToDate
    {
        get => _filterToDate;
        set => SetProperty(ref _filterToDate, value);
    }

    public InvoiceStatus? SelectedStatusFilter
    {
        get => _selectedStatusFilter;
        set => SetProperty(ref _selectedStatusFilter, value);
    }

    public InvoiceSummaryDto? SelectedInvoice
    {
        get => _selectedInvoice;
        set
        {
            if (SetProperty(ref _selectedInvoice, value))
            {
                OnPropertyChanged(nameof(HasSelectedInvoice));
                OnPropertyChanged(nameof(CanCancelSelectedInvoice));
                OnPropertyChanged(nameof(CanEditSelectedInvoice));
                OnPropertyChanged(nameof(CanConvertSelectedQuotation));
            }
        }
    }

    public InvoiceDto? SelectedInvoiceDetail
    {
        get => _selectedInvoiceDetail;
        set
        {
            if (SetProperty(ref _selectedInvoiceDetail, value))
            {
                OnPropertyChanged(nameof(HasSelectedInvoice));
            }
        }
    }

    public string CancelReason
    {
        get => _cancelReason;
        set
        {
            if (SetProperty(ref _cancelReason, value))
            {
                OnPropertyChanged(nameof(CanCancelSelectedInvoice));
            }
        }
    }

    public bool IsEditModalOpen
    {
        get => _isEditModalOpen;
        set => SetProperty(ref _isEditModalOpen, value);
    }

    public CustomerDto? EditSelectedCustomer
    {
        get => _editSelectedCustomer;
        set => SetProperty(ref _editSelectedCustomer, value);
    }

    public ProductDto? EditSelectedProduct
    {
        get => _editSelectedProduct;
        set => SetProperty(ref _editSelectedProduct, value);
    }

    public decimal EditAddQty
    {
        get => _editAddQty;
        set => SetProperty(ref _editAddQty, value);
    }

    public string EditNotes
    {
        get => _editNotes;
        set => SetProperty(ref _editNotes, value);
    }

    public IAsyncRelayCommand LoadInvoicesCommand { get; }
    public IAsyncRelayCommand<InvoiceSummaryDto?> SelectInvoiceCommand { get; }
    public IAsyncRelayCommand<string?> SetStatusFilterCommand { get; }
    public IAsyncRelayCommand CancelSelectedInvoiceCommand { get; }
    public IAsyncRelayCommand ConvertSelectedQuotationCommand { get; }
    public IAsyncRelayCommand ViewSelectedInvoicePdfCommand { get; }
    public IAsyncRelayCommand OpenEditInvoiceModalCommand { get; }
    public IRelayCommand CloseEditInvoiceModalCommand { get; }
    public IRelayCommand AddEditLineCommand { get; }
    public IRelayCommand<InvoiceEditDraftLine?> RemoveEditLineCommand { get; }
    public IAsyncRelayCommand SaveEditedInvoiceCommand { get; }

    public bool HasSelectedInvoice => SelectedInvoice is not null;

    public bool CanEditSelectedInvoice =>
        SelectedInvoice is not null
        && SelectedInvoice.Status != InvoiceStatus.Cancelled;

    public bool CanConvertSelectedQuotation =>
        SelectedInvoice is not null
        && SelectedInvoice.InvoiceType == InvoiceType.Quotation
        && SelectedInvoice.Status != InvoiceStatus.Cancelled;

    public bool CanCancelSelectedInvoice =>
        SelectedInvoice is not null
        && SelectedInvoice.Status != InvoiceStatus.Cancelled
        && HasCancelPermission;

    private bool HasCancelPermission =>
        _session.CurrentAuth?.Permissions.Any(p => string.Equals(p, "invoices.cancel", StringComparison.OrdinalIgnoreCase)) == true;

    public InvoicesViewModel(IBillMateApi api, ClientSessionState session, IPdfViewerService? pdfViewer = null)
    {
        _api = api;
        _session = session;
        _pdfViewer = pdfViewer;

        LoadInvoicesCommand = new AsyncRelayCommand(LoadInvoicesAsync);
        SelectInvoiceCommand = new AsyncRelayCommand<InvoiceSummaryDto?>(invoice => SelectInvoiceAsync(invoice));
        SetStatusFilterCommand = new AsyncRelayCommand<string?>(status => SetStatusFilterAsync(status));
        CancelSelectedInvoiceCommand = new AsyncRelayCommand(CancelSelectedInvoiceAsync);
        ConvertSelectedQuotationCommand = new AsyncRelayCommand(ConvertSelectedQuotationAsync);
        ViewSelectedInvoicePdfCommand = new AsyncRelayCommand(ViewSelectedInvoicePdfAsync);
        OpenEditInvoiceModalCommand = new AsyncRelayCommand(OpenEditInvoiceModalAsync);
        CloseEditInvoiceModalCommand = new RelayCommand(() => IsEditModalOpen = false);
        AddEditLineCommand = new RelayCommand(AddEditLine);
        RemoveEditLineCommand = new RelayCommand<InvoiceEditDraftLine?>(RemoveEditLine);
        SaveEditedInvoiceCommand = new AsyncRelayCommand(SaveEditedInvoiceAsync);
    }

    public async Task LoadInvoicesAsync(CancellationToken ct = default)
    {
        await SafeExecuteAsync(async () =>
        {
            if (FilterToDate.Date < FilterFromDate.Date)
            {
                FilterToDate = FilterFromDate;
            }

            var from = ToUtcStartOfDay(FilterFromDate);
            var to = ToUtcEndOfDay(FilterToDate);
            var result = await _api.QueryInvoicesAsync(from, to, SelectedStatusFilter, page: 1, pageSize: 100, ct);

            Invoices.Clear();
            foreach (var inv in result.OrderByDescending(i => i.InvoiceDate))
            {
                Invoices.Add(inv);
            }

            IsEmpty = Invoices.Count == 0;

            if (SelectedInvoice is not null)
            {
                var existing = Invoices.FirstOrDefault(i => i.Id == SelectedInvoice.Id);
                SelectedInvoice = existing;
                if (existing is null)
                {
                    SelectedInvoiceDetail = null;
                }
            }
        });
    }

    public async Task SelectInvoiceAsync(InvoiceSummaryDto? invoice, CancellationToken ct = default)
    {
        SelectedInvoice = invoice;

        if (invoice is null)
        {
            SelectedInvoiceDetail = null;
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            SelectedInvoiceDetail = await _api.GetInvoiceByIdAsync(invoice.Id, ct);
        }, showLoading: false);
    }

    public async Task SetStatusFilterAsync(string? statusCode, CancellationToken ct = default)
    {
        SelectedStatusFilter = statusCode?.ToUpperInvariant() switch
        {
            null or "" or "ALL" => null,
            "DRAFT" => InvoiceStatus.Draft,
            "HOLD" => InvoiceStatus.Hold,
            "CONFIRMED" => InvoiceStatus.Confirmed,
            "PARTIAL" => InvoiceStatus.Partial,
            "PAID" => InvoiceStatus.Paid,
            "CANCELLED" => InvoiceStatus.Cancelled,
            _ => null
        };

        await LoadInvoicesAsync(ct);
    }

    public async Task CancelSelectedInvoiceAsync(CancellationToken ct = default)
    {
        if (!CanCancelSelectedInvoice || SelectedInvoice is null)
            return;

        var reason = CancelReason.Trim();
        if (reason.Length < 5)
        {
            SetError("VAL_001", "Please enter a cancellation reason (minimum 5 characters).");
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            await _api.CancelInvoiceAsync(SelectedInvoice.Id, new CancelInvoiceBody(reason), ct);

            ToastMessage = $"Invoice {SelectedInvoice.InvoiceNumber} cancelled.";
            CancelReason = string.Empty;

            await LoadInvoicesAsync(ct);

            var refreshed = Invoices.FirstOrDefault(i => i.Id == SelectedInvoice.Id);
            SelectedInvoice = refreshed;
            if (refreshed is not null)
            {
                SelectedInvoiceDetail = await _api.GetInvoiceByIdAsync(refreshed.Id, ct);
            }
        });
    }

    public async Task ConvertSelectedQuotationAsync(CancellationToken ct = default)
    {
        if (!CanConvertSelectedQuotation || SelectedInvoice is null)
            return;

        await SafeExecuteAsync(async () =>
        {
            var converted = await _api.ConvertQuotationToInvoiceAsync(SelectedInvoice.Id, ct);
            ToastMessage = $"Converted quotation to Tax Invoice {converted.InvoiceNumber}.";
            await LoadInvoicesAsync(ct);
            var item = Invoices.FirstOrDefault(i => i.Id == converted.Id);
            if (item is not null)
                await SelectInvoiceAsync(item, ct);
        });
    }

    public async Task ViewSelectedInvoicePdfAsync(CancellationToken ct = default)
    {
        if (SelectedInvoice is null) return;

        await SafeExecuteAsync(async () =>
        {
            var resp = await _api.GetInvoicePdfAsync(SelectedInvoice.Id, InvoicePageFormat.A4, ct);
            resp.EnsureSuccessStatusCode();
            var bytes = await resp.Content.ReadAsByteArrayAsync(ct);

            var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "BillMate", "Invoices", "PDF");
            Directory.CreateDirectory(dir);
            var safeName = $"{SelectedInvoice.InvoiceNumber.Replace('/', '-')}.pdf";
            var fullPath = Path.Combine(dir, safeName);
            await File.WriteAllBytesAsync(fullPath, bytes, ct);

            if (_pdfViewer is not null)
            {
                var msg = $"Hello from {_session.BusinessName}! Please find attached Invoice {SelectedInvoice.InvoiceNumber} (Total: ₹{SelectedInvoice.GrandTotal:N2}).";
                await _pdfViewer.OpenPdfAsync(new PdfDocumentRequest(
                    FilePath: fullPath,
                    Title: $"Bill Preview — {SelectedInvoice.InvoiceNumber}",
                    InvoiceId: SelectedInvoice.Id,
                    InvoiceNumber: SelectedInvoice.InvoiceNumber,
                    WhatsAppMessage: msg), ct);
            }
            else
            {
                ToastMessage = $"PDF saved at {fullPath}";
            }
        });
    }

    public string BuildWhatsAppShareUrl(string? customerPhone = null)
    {
        if (SelectedInvoice is null) return string.Empty;
        var upiLine = !string.IsNullOrWhiteSpace(_session.UpiVpa) && SelectedInvoice.AmountDue > 0
            ? $"\nPay via UPI: {_session.UpiVpa} (Amount: ₹{SelectedInvoice.AmountDue:N2})"
            : string.Empty;
        var text = $"Hello from {_session.BusinessName}!\nInvoice: {SelectedInvoice.InvoiceNumber}\nTotal: ₹{SelectedInvoice.GrandTotal:N2}\nPaid: ₹{SelectedInvoice.AmountPaid:N2}\nBalance Due: ₹{SelectedInvoice.AmountDue:N2}{upiLine}";
        var encoded = Uri.EscapeDataString(text);
        var cleanPhone = new string((customerPhone ?? string.Empty).Where(char.IsDigit).ToArray());
        if (cleanPhone.Length == 10) cleanPhone = "91" + cleanPhone;
        return string.IsNullOrEmpty(cleanPhone)
            ? $"https://wa.me/?text={encoded}"
            : $"https://wa.me/{cleanPhone}?text={encoded}";
    }

    private static DateTimeOffset ToUtcStartOfDay(DateTime localDate)
    {
        var local = new DateTimeOffset(localDate.Date, TimeZoneInfo.Local.GetUtcOffset(localDate.Date));
        return local.ToUniversalTime();
    }

    private static DateTimeOffset ToUtcEndOfDay(DateTime localDate)
    {
        var endLocal = localDate.Date.AddDays(1).AddTicks(-1);
        var local = new DateTimeOffset(endLocal, TimeZoneInfo.Local.GetUtcOffset(endLocal));
        return local.ToUniversalTime();
    }

    public async Task OpenEditInvoiceModalAsync(CancellationToken ct = default)
    {
        if (!CanEditSelectedInvoice || SelectedInvoice is null) return;

        await SafeExecuteAsync(async () =>
        {
            var detail = SelectedInvoiceDetail ?? await _api.GetInvoiceByIdAsync(SelectedInvoice.Id, ct);
            SelectedInvoiceDetail = detail;

            if (AvailableProducts.Count == 0)
            {
                var products = await _api.SearchProductsAsync(limit: 200, ct: ct);
                AvailableProducts.Clear();
                foreach (var p in products) AvailableProducts.Add(p);
            }

            if (AvailableCustomers.Count == 0)
            {
                var customers = await _api.SearchCustomersAsync(limit: 200, ct: ct);
                AvailableCustomers.Clear();
                foreach (var c in customers) AvailableCustomers.Add(c);
            }

            EditSelectedCustomer = detail.CustomerId.HasValue
                ? AvailableCustomers.FirstOrDefault(c => c.Id == detail.CustomerId.Value)
                : null;
            EditNotes = detail.Notes ?? string.Empty;
            EditAddQty = 1m;
            EditDraftLines.Clear();
            foreach (var item in detail.Items)
            {
                EditDraftLines.Add(new InvoiceEditDraftLine(item.ProductId, item.ItemName, item.Quantity, item.UnitPrice, item.DiscountAmount));
            }
            IsEditModalOpen = true;
        });
    }

    private void AddEditLine()
    {
        if (EditSelectedProduct is null || EditAddQty <= 0m) return;
        EditDraftLines.Add(new InvoiceEditDraftLine(
            EditSelectedProduct.Id,
            EditSelectedProduct.Name,
            EditAddQty,
            EditSelectedProduct.SellingPrice,
            0m));
        EditAddQty = 1m;
    }

    private void RemoveEditLine(InvoiceEditDraftLine? line)
    {
        if (line is not null)
            EditDraftLines.Remove(line);
    }

    public async Task SaveEditedInvoiceAsync(CancellationToken ct = default)
    {
        if (SelectedInvoice is null || EditDraftLines.Count == 0)
        {
            SetError("VAL_002", "At least one item is required to update the bill.");
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            var items = EditDraftLines
                .Select(l => new CreateInvoiceLineInput(l.ProductId, l.Quantity, l.UnitPrice, l.DiscountAmount))
                .ToArray();

            var updated = await _api.UpdateInvoiceAsync(
                SelectedInvoice.Id,
                new UpdateInvoiceBody(items, EditSelectedCustomer?.Id, Notes: EditNotes),
                ct);

            IsEditModalOpen = false;
            ToastMessage = $"Updated {updated.InvoiceNumber} (Total: ₹{updated.GrandTotal:N2}).";
            await LoadInvoicesAsync(ct);

            var refreshed = Invoices.FirstOrDefault(i => i.Id == updated.Id);
            SelectedInvoice = refreshed;
            SelectedInvoiceDetail = updated;
        });
    }
}

public sealed partial class InvoiceEditDraftLine : ObservableObject
{
    public Guid ProductId { get; }
    public string ItemName { get; }

    [ObservableProperty]
    private decimal _quantity;

    [ObservableProperty]
    private decimal _unitPrice;

    [ObservableProperty]
    private decimal _discountAmount;

    public InvoiceEditDraftLine(Guid productId, string itemName, decimal quantity, decimal unitPrice, decimal discountAmount)
    {
        ProductId = productId;
        ItemName = itemName;
        Quantity = quantity;
        UnitPrice = unitPrice;
        DiscountAmount = discountAmount;
    }
}
