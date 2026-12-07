using System.Collections.ObjectModel;
using BillMate.Application.Features.Categories;
using BillMate.Application.Features.Products;
using BillMate.ClientCore.Api;
using BillMate.ClientCore.Services;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;

namespace BillMate.ClientCore.ViewModels;

public sealed partial class InventoryViewModel : StatefulViewModelBase
{
    private readonly IBillMateApi _api;
    private readonly INavigationService? _navigation;

    public ObservableCollection<TaxSlabDto> TaxSlabs { get; } = [];
    public ObservableCollection<ProductDto> Products { get; } = [];
    public ObservableCollection<ProductDto> FilteredProducts { get; } = [];
    public ObservableCollection<CategoryDto> Categories { get; } = [];
    public ObservableCollection<CategoryDto> SubCategories { get; } = [];

    [ObservableProperty]
    private CategoryDto? _selectedParentCategory;

    [ObservableProperty]
    private CategoryDto? _selectedSubCategory;

    [ObservableProperty]
    private CategoryDto? _newProductParentCategory;

    [ObservableProperty]
    private CategoryDto? _newProductSubCategory;

    public ObservableCollection<CategoryDto> NewProductSubCategories { get; } = [];

    [ObservableProperty]
    private bool _isCategoryDialogOpen;

    [ObservableProperty]
    private string _newCategoryName = string.Empty;

    [ObservableProperty]
    private CategoryDto? _newCategoryParent;

    [ObservableProperty]
    private string _searchQuery = string.Empty;

    [ObservableProperty]
    private int _selectedFilterIndex = 0; // 0 = All, 1 = Low Stock, 2 = Out of Stock

    [ObservableProperty]
    private ProductDto? _selectedProduct;

    [ObservableProperty]
    private bool _isAdjustDialogOpen;

    [ObservableProperty]
    private decimal _stockDelta = 10m;

    [ObservableProperty]
    private string _stockAdjustmentReason = "Supplier Delivery / Restock";

    [ObservableProperty]
    private bool _isNewProductDialogOpen;

    // New Product form fields
    [ObservableProperty]
    private string _newProductName = string.Empty;

    [ObservableProperty]
    private string _newProductSku = string.Empty;

    [ObservableProperty]
    private string _newProductBarcode = string.Empty;

    [ObservableProperty]
    private decimal _newProductSellingPrice;

    [ObservableProperty]
    private decimal _newProductPurchasePrice;

    [ObservableProperty]
    private decimal _newProductMrp;

    [ObservableProperty]
    private decimal _newProductOpeningStock;

    [ObservableProperty]
    private decimal _newProductLowStockThreshold = 10m;

    [ObservableProperty]
    private string _newProductUnit = "PCS";

    [ObservableProperty]
    private string _newProductImagePath = string.Empty;

    [ObservableProperty]
    private bool _hasSelectedImage;

    [ObservableProperty]
    private TaxSlabDto? _selectedTaxSlab;

    public InventoryViewModel(IBillMateApi api, INavigationService? navigation = null)
    {
        _api = api;
        _navigation = navigation;
    }

    [RelayCommand]
    public async Task NavigateToPosAsync()
    {
        if (_navigation != null)
        {
            await _navigation.NavigateToAsync("//pos");
        }
    }

    [RelayCommand]
    public async Task NavigateToDashboardAsync()
    {
        if (_navigation != null)
        {
            await _navigation.NavigateToAsync("//dashboard");
        }
    }

    partial void OnSearchQueryChanged(string value) => ApplyFilter();
    partial void OnSelectedFilterIndexChanged(int value) => ApplyFilter();
    partial void OnSelectedParentCategoryChanged(CategoryDto? value)
    {
        SubCategories.Clear();
        if (value is not null)
        {
            foreach (var c in value.Children) SubCategories.Add(c);
        }
        SelectedSubCategory = null;
        ApplyFilter();
    }
    partial void OnSelectedSubCategoryChanged(CategoryDto? value) => ApplyFilter();
    partial void OnNewProductParentCategoryChanged(CategoryDto? value)
    {
        NewProductSubCategories.Clear();
        if (value is not null)
        {
            foreach (var c in value.Children) NewProductSubCategories.Add(c);
        }
        NewProductSubCategory = null;
    }

    [RelayCommand]
    public async Task LoadInventoryAsync(CancellationToken ct = default)
    {
        await SafeExecuteAsync(async () =>
        {
            await LoadTaxSlabsAsync(ct);

            try
            {
                var cats = await _api.GetCategoriesAsync(ct);
                Categories.Clear();
                foreach (var c in cats) Categories.Add(c);
            }
            catch { }

            var activeCatId = SelectedSubCategory?.Id ?? SelectedParentCategory?.Id;
            var list = await _api.SearchProductsAsync(null, 200, activeCatId, ct);
            Products.Clear();
            foreach (var p in list) Products.Add(p);
            ApplyFilter();
            IsEmpty = Products.Count == 0;
        });
    }

    private async Task LoadTaxSlabsAsync(CancellationToken ct)
    {
        var slabs = await _api.GetTaxSlabsAsync(ct);
        var previousId = SelectedTaxSlab?.Id;
        TaxSlabs.Clear();
        foreach (var slab in slabs) TaxSlabs.Add(slab);

        SelectedTaxSlab = (previousId.HasValue ? TaxSlabs.FirstOrDefault(s => s.Id == previousId.Value) : null)
            ?? TaxSlabs.FirstOrDefault(s => s.IsDefault)
            ?? TaxSlabs.FirstOrDefault();
    }

    [RelayCommand]
    public async Task CreateCategoryAsync(CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(NewCategoryName))
        {
            ToastMessage = "Category name is required.";
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            await _api.CreateCategoryAsync(new CreateCategoryCommand(NewCategoryName.Trim(), NewCategoryParent?.Id), ct);
            ToastMessage = $"Category '{NewCategoryName.Trim()}' created.";
            NewCategoryName = string.Empty;
            NewCategoryParent = null;
            IsCategoryDialogOpen = false;
            await LoadInventoryAsync(ct);
        });
    }

    public void ApplyFilter()
    {
        FilteredProducts.Clear();
        var q = SearchQuery.Trim();

        IEnumerable<ProductDto> query = Products;

        if (!string.IsNullOrWhiteSpace(q))
        {
            query = query.Where(p =>
                p.Name.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                p.Sku.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                (p.Barcode != null && p.Barcode.Contains(q, StringComparison.OrdinalIgnoreCase)));
        }

        if (SelectedSubCategory is not null)
        {
            query = query.Where(p => p.CategoryId == SelectedSubCategory.Id);
        }
        else if (SelectedParentCategory is not null)
        {
            var validIds = new HashSet<Guid> { SelectedParentCategory.Id };
            foreach (var child in SelectedParentCategory.Children) validIds.Add(child.Id);
            query = query.Where(p => p.CategoryId.HasValue && validIds.Contains(p.CategoryId.Value));
        }

        query = SelectedFilterIndex switch
        {
            1 => query.Where(p => !p.IsService && p.CurrentStock <= p.LowStockThreshold && p.CurrentStock > 0),
            2 => query.Where(p => !p.IsService && p.CurrentStock <= 0),
            _ => query
        };

        foreach (var item in query) FilteredProducts.Add(item);
    }

    [RelayCommand]
    public void OpenAdjustStock(ProductDto product)
    {
        SelectedProduct = product;
        StockDelta = 10m;
        StockAdjustmentReason = "Supplier Delivery / Restock";
        IsAdjustDialogOpen = true;
    }

    [RelayCommand]
    public void CloseAdjustStock()
    {
        IsAdjustDialogOpen = false;
        SelectedProduct = null;
    }

    [RelayCommand]
    public async Task SubmitAdjustStockAsync(CancellationToken ct = default)
    {
        if (SelectedProduct == null || StockDelta == 0) return;

        await SafeExecuteAsync(async () =>
        {
            var updated = await _api.AdjustStockAsync(
                SelectedProduct.Id,
                new StockAdjustBody(StockDelta, StockAdjustmentReason.Trim()),
                ct);

            ToastMessage = $"Stock for '{updated.Name}' updated to {updated.CurrentStock:0.#} {updated.Unit}.";
            IsAdjustDialogOpen = false;
            SelectedProduct = null;

            await LoadInventoryAsync(ct);
        });
    }

    [RelayCommand]
    public async Task QuickAddStockAsync(ProductDto product, CancellationToken ct = default)
    {
        await SafeExecuteAsync(async () =>
        {
            var updated = await _api.AdjustStockAsync(
                product.Id,
                new StockAdjustBody(10m, "Quick Counter Restock (+10)"),
                ct);

            ToastMessage = $"+10 added to '{updated.Name}'. New stock: {updated.CurrentStock:0.#}";
            await LoadInventoryAsync(ct);
        });
    }

    [RelayCommand]
    public async Task QuickDeductStockAsync(ProductDto product, CancellationToken ct = default)
    {
        if (product.CurrentStock <= 0) return;

        await SafeExecuteAsync(async () =>
        {
            var updated = await _api.AdjustStockAsync(
                product.Id,
                new StockAdjustBody(-1m, "Damaged / Discarded (-1)"),
                ct);

            ToastMessage = $"-1 deducted from '{updated.Name}'. Remaining: {updated.CurrentStock:0.#}";
            await LoadInventoryAsync(ct);
        });
    }

    [RelayCommand]
    public void OpenNewProductDialog()
    {
        NewProductName = string.Empty;
        NewProductSku = $"SKU-{DateTime.Now:MMddHHmm}";
        NewProductBarcode = string.Empty;
        NewProductSellingPrice = 0m;
        NewProductPurchasePrice = 0m;
        NewProductMrp = 0m;
        NewProductOpeningStock = 10m;
        NewProductLowStockThreshold = 5m;
        NewProductUnit = "PCS";
        NewProductImagePath = string.Empty;
        HasSelectedImage = false;
        SelectedTaxSlab = TaxSlabs.FirstOrDefault(s => s.IsDefault) ?? TaxSlabs.FirstOrDefault();
        IsNewProductDialogOpen = true;
    }

    [RelayCommand]
    public void SetProductImage(string path)
    {
        NewProductImagePath = path;
        HasSelectedImage = !string.IsNullOrWhiteSpace(path);
    }

    [RelayCommand]
    public void ClearProductImage()
    {
        NewProductImagePath = string.Empty;
        HasSelectedImage = false;
    }

    [RelayCommand]
    public void CloseNewProductDialog()
    {
        IsNewProductDialogOpen = false;
    }

    [RelayCommand]
    public async Task SubmitNewProductAsync(CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(NewProductName) || string.IsNullOrWhiteSpace(NewProductSku))
        {
            ToastMessage = "Product Name and SKU are required.";
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            if (SelectedTaxSlab is null)
            {
                await LoadTaxSlabsAsync(ct);
            }

            if (SelectedTaxSlab is null)
            {
                ToastMessage = "No tax slabs configured for this business.";
                return;
            }

            var cmd = new CreateProductCommand(
                TaxSlabId: SelectedTaxSlab.Id,
                Sku: NewProductSku.Trim().ToUpperInvariant(),
                Name: NewProductName.Trim(),
                SellingPrice: NewProductSellingPrice,
                PurchasePrice: NewProductPurchasePrice,
                Mrp: NewProductMrp > 0 ? NewProductMrp : NewProductSellingPrice,
                OpeningStock: NewProductOpeningStock,
                LowStockThreshold: NewProductLowStockThreshold,
                Unit: NewProductUnit.Trim().ToUpperInvariant(),
                Barcode: string.IsNullOrWhiteSpace(NewProductBarcode) ? null : NewProductBarcode.Trim(),
                IsService: false,
                IsTaxInclusive: true,
                ImagePath: string.IsNullOrWhiteSpace(NewProductImagePath) ? null : NewProductImagePath.Trim(),
                CategoryId: NewProductSubCategory?.Id ?? NewProductParentCategory?.Id);

            var created = await _api.CreateProductAsync(cmd, ct);
            ToastMessage = $"Product '{created.Name}' created successfully with {created.CurrentStock:0.#} {created.Unit} stock!";
            IsNewProductDialogOpen = false;

            await LoadInventoryAsync(ct);
        });
    }

    [RelayCommand]
    public async Task ImportProductsAsync(IReadOnlyList<BulkImportProductItem> items, CancellationToken ct = default)
    {
        if (items is null || items.Count == 0)
        {
            ToastMessage = "No items to import.";
            return;
        }

        await SafeExecuteAsync(async () =>
        {
            var result = await _api.BulkImportProductsAsync(new BulkImportProductsCommand(items), ct);
            ToastMessage = $"Bulk import complete: {result.ImportedCount} added, {result.UpdatedCount} updated ({result.TotalProcessed} total).";
            await LoadInventoryAsync(ct);
        });
    }
}
