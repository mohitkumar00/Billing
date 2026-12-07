using BillMate.ClientCore.ViewModels;

namespace BillMate.App.Views;

public partial class ShopLoginPage : ContentPage
{
    public ShopLoginPage(ShopLoginViewModel vm)
    {
        InitializeComponent();
        BindingContext = vm;
    }
}
