using BillMate.ClientCore.ViewModels;

namespace BillMate.App.Views;

public partial class PinLoginPage : ContentPage
{
    private readonly PinLoginViewModel _vm;

    public PinLoginPage(PinLoginViewModel vm)
    {
        InitializeComponent();
        BindingContext = _vm = vm;
    }

    protected override async void OnAppearing()
    {
        base.OnAppearing();
        await _vm.LoadShopUsersCommand.ExecuteAsync(null);
    }

    private void OnUserChipClicked(object? sender, EventArgs e)
    {
        if (sender is Button btn && btn.CommandParameter is BillMate.Application.Features.Auth.ShopUserDto user)
        {
            _vm.SelectedUserId = user.Id;
            _vm.ToastMessage = $"Selected: {user.FullName} ({user.RoleName})";
        }
    }
}
