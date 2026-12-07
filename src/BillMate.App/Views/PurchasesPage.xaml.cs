using BillMate.Application.Features.Parties;
using BillMate.ClientCore.ViewModels;

namespace BillMate.App.Views;

public partial class PurchasesPage : ContentPage
{
    private readonly PurchasesViewModel _vm;

    public PurchasesPage(PurchasesViewModel vm)
    {
        InitializeComponent();
        BindingContext = _vm = vm;
    }

    protected override async void OnAppearing()
    {
        base.OnAppearing();
        await _vm.LoadCommand.ExecuteAsync(null);
    }

    private void OnOpenAddSupplierClicked(object? sender, EventArgs e) => _vm.IsAddSupplierOpen = true;
    private void OnCloseAddSupplierClicked(object? sender, EventArgs e) => _vm.IsAddSupplierOpen = false;
    private void OnOpenCreatePoClicked(object? sender, EventArgs e) => _vm.OpenNewPoModal();
    private void OnCloseCreatePoClicked(object? sender, EventArgs e) => _vm.IsCreatePoModalOpen = false;
    private void OnCloseReceiveClicked(object? sender, EventArgs e) => _vm.IsReceiveModalOpen = false;

    private async void OnCancelPoClicked(object? sender, EventArgs e)
    {
        if (sender is Button { CommandParameter: PurchaseOrderDto po })
        {
            var confirm = await DisplayAlertAsync(
                "Cancel Purchase Bill",
                $"Cancel {po.PoNumber} ({po.SupplierName})?\n\nIf already received, this will reverse the added stock and unpaid payable.",
                "Cancel Bill",
                "Keep");
            if (confirm)
            {
                await _vm.CancelPurchaseOrderCommand.ExecuteAsync(po);
            }
        }
    }

    private async void OnPickBillFileClicked(object? sender, EventArgs e)
    {
        try
        {
            var options = new PickOptions
            {
                PickerTitle = "Select Vendor Bill (PDF or Image)",
                FileTypes = new FilePickerFileType(new Dictionary<DevicePlatform, IEnumerable<string>>
                {
                    { DevicePlatform.WinUI, (string[])[".pdf", ".png", ".jpg", ".jpeg", ".webp"] },
                    { DevicePlatform.Android, (string[])["application/pdf", "image/*"] }
                })
            };

            var result = await FilePicker.Default.PickAsync(options);
            if (result is not null)
            {
                _vm.DraftBillFilePath = result.FullPath;
                _vm.DraftBillFileName = result.FileName;
            }
        }
        catch (Exception ex)
        {
            _vm.ToastMessage = $"Could not pick file: {ex.Message}";
        }
    }

    private async void OnViewBillClicked(object? sender, EventArgs e)
    {
        if (sender is Button { CommandParameter: PurchaseOrderDto po })
        {
            await _vm.ViewPoBillCommand.ExecuteAsync(po);
        }
    }
}
