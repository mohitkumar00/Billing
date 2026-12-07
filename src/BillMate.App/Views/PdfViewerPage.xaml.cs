using BillMate.Application.Common.Interfaces;
using BillMate.ClientCore.Api;
using BillMate.ClientCore.Services;

namespace BillMate.App.Views;

public partial class PdfViewerPage : ContentPage
{
    private readonly PdfDocumentRequest _request;
    private readonly IBillMateApi _api;
    private readonly ClientSessionState _session;
    private string _currentFilePath;
    private string? _customerPhone;
    private bool _pendingAutoPrint;
    private InvoicePageFormat _currentFormat = InvoicePageFormat.A4;

    public PdfViewerPage(PdfDocumentRequest request, IBillMateApi api, ClientSessionState session)
    {
        InitializeComponent();
        _request = request;
        _api = api;
        _session = session;
        _currentFilePath = request.FilePath;
        _customerPhone = request.CustomerPhone;
        _pendingAutoPrint = request.AutoPrint;

        TitleLabel.Text = string.IsNullOrWhiteSpace(request.Title) ? "Bill Preview" : request.Title;
        FormatSwitcherPanel.IsVisible = request.InvoiceId.HasValue;
        UpdatePathLabels();
    }

    protected override async void OnAppearing()
    {
        base.OnAppearing();
        await LoadCurrentPdfAsync();
    }

    private void UpdatePathLabels()
    {
        SubtitleLabel.Text = Path.GetFileName(_currentFilePath);
        FooterPathLabel.Text = $"Saved locally: {_currentFilePath}";
    }

    private async Task LoadCurrentPdfAsync()
    {
        if (string.IsNullOrWhiteSpace(_currentFilePath) || !File.Exists(_currentFilePath))
        {
            ShowStatus($"PDF file not found: {_currentFilePath}");
            return;
        }

        LoadingOverlay.IsVisible = true;
        try
        {
#if ANDROID
            WebViewContainer.IsVisible = false;
            AndroidPagesScroll.IsVisible = true;
            await RenderPdfPagesForAndroidAsync(_currentFilePath);
#else
            AndroidPagesScroll.IsVisible = false;
            WebViewContainer.IsVisible = true;
            var fileUri = new Uri(_currentFilePath).AbsoluteUri;
            PdfWebView.Source = new UrlWebViewSource { Url = fileUri };
#endif
        }
        finally
        {
            LoadingOverlay.IsVisible = false;
        }
    }

#if ANDROID
    private async Task RenderPdfPagesForAndroidAsync(string pdfPath)
    {
        AndroidPagesStack.Children.Clear();
        await Task.Run(() =>
        {
            using var fd = Android.OS.ParcelFileDescriptor.Open(
                new Java.IO.File(pdfPath),
                Android.OS.ParcelFileMode.ReadOnly);
            if (fd is null) return;

            using var renderer = new Android.Graphics.Pdf.PdfRenderer(fd);
            var pageImages = new List<ImageSource>(renderer.PageCount);
            for (var i = 0; i < renderer.PageCount; i++)
            {
                using var page = renderer.OpenPage(i);
                var width = Math.Max(1, page.Width * 2);
                var height = Math.Max(1, page.Height * 2);
                using var bitmap = Android.Graphics.Bitmap.CreateBitmap(width, height, Android.Graphics.Bitmap.Config.Argb8888!);
                if (bitmap is null) continue;
                bitmap.EraseColor(Android.Graphics.Color.White);
                page.Render(bitmap, null, null, Android.Graphics.Pdf.PdfRenderMode.ForDisplay);

                var outPath = Path.Combine(FileSystem.CacheDirectory, $"pdf_page_{Guid.NewGuid():N}_{i}.png");
                using (var fs = File.Create(outPath))
                {
                    bitmap.Compress(Android.Graphics.Bitmap.CompressFormat.Png!, 100, fs);
                }
                pageImages.Add(ImageSource.FromFile(outPath));
            }

            MainThread.BeginInvokeOnMainThread(() =>
            {
                foreach (var src in pageImages)
                {
                    AndroidPagesStack.Children.Add(new Border
                    {
                        StrokeThickness = 1,
                        Stroke = Colors.Gray,
                        BackgroundColor = Colors.White,
                        Content = new Image
                        {
                            Source = src,
                            Aspect = Aspect.AspectFit,
                            HorizontalOptions = LayoutOptions.Fill
                        }
                    });
                }
            });
        });
    }
#endif

    private async void OnWebViewNavigated(object? sender, WebNavigatedEventArgs e)
    {
        if (_pendingAutoPrint && e.Result == WebNavigationResult.Success)
        {
            _pendingAutoPrint = false;
            await PrintCurrentPdfAsync();
        }
    }

    private async void OnFormatA4Clicked(object? sender, EventArgs e)
        => await SwitchFormatAsync(InvoicePageFormat.A4);

    private async void OnFormatThermal80Clicked(object? sender, EventArgs e)
        => await SwitchFormatAsync(InvoicePageFormat.Thermal80mm);

    private async void OnFormatA5Clicked(object? sender, EventArgs e)
        => await SwitchFormatAsync(InvoicePageFormat.A5);

    private async Task SwitchFormatAsync(InvoicePageFormat format)
    {
        if (!_request.InvoiceId.HasValue || _currentFormat == format)
            return;

        LoadingOverlay.IsVisible = true;
        try
        {
            var response = await _api.GetInvoicePdfAsync(_request.InvoiceId.Value, format);
            if (!response.IsSuccessStatusCode)
            {
                ShowStatus($"Could not generate {format} PDF.");
                return;
            }

            var bytes = await response.Content.ReadAsByteArrayAsync();
            if (bytes.Length == 0)
            {
                ShowStatus("Received an empty PDF from server.");
                return;
            }

            var folder = Path.GetDirectoryName(_currentFilePath)
                ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "BillMate", "Invoices");
            Directory.CreateDirectory(folder);

            var baseName = (_request.InvoiceNumber ?? Path.GetFileNameWithoutExtension(_currentFilePath))
                .Replace('/', '-');
            var suffix = format switch
            {
                InvoicePageFormat.Thermal80mm => "_80mm",
                InvoicePageFormat.A5 => "_A5",
                _ => string.Empty
            };
            var targetPath = Path.Combine(folder, $"{baseName}{suffix}.pdf");
            await File.WriteAllBytesAsync(targetPath, bytes);

            _currentFilePath = targetPath;
            _currentFormat = format;
            UpdateFormatButtons(format);
            UpdatePathLabels();
            await LoadCurrentPdfAsync();
        }
        catch (Exception ex)
        {
            ShowStatus($"Failed to switch format: {ex.Message}");
        }
        finally
        {
            LoadingOverlay.IsVisible = false;
        }
    }

    private void UpdateFormatButtons(InvoicePageFormat format)
    {
        var activeBg = Color.FromArgb("#1565C0");
        var activeText = Colors.White;
        var inactiveBg = Color.FromArgb("#27272A");
        var inactiveText = Color.FromArgb("#E2E8F0");

        BtnFormatA4.BackgroundColor = format == InvoicePageFormat.A4 ? activeBg : inactiveBg;
        BtnFormatA4.TextColor = format == InvoicePageFormat.A4 ? activeText : inactiveText;

        BtnFormatThermal80.BackgroundColor = format == InvoicePageFormat.Thermal80mm ? activeBg : inactiveBg;
        BtnFormatThermal80.TextColor = format == InvoicePageFormat.Thermal80mm ? activeText : inactiveText;

        BtnFormatA5.BackgroundColor = format == InvoicePageFormat.A5 ? activeBg : inactiveBg;
        BtnFormatA5.TextColor = format == InvoicePageFormat.A5 ? activeText : inactiveText;
    }

    private async void OnSaveAsClicked(object? sender, EventArgs e)
    {
        if (!File.Exists(_currentFilePath))
        {
            ShowStatus("PDF file is not available to save.");
            return;
        }

        try
        {
#if WINDOWS
            var picker = new Windows.Storage.Pickers.FileSavePicker
            {
                SuggestedStartLocation = Windows.Storage.Pickers.PickerLocationId.DocumentsLibrary,
                SuggestedFileName = Path.GetFileNameWithoutExtension(_currentFilePath)
            };
            picker.FileTypeChoices.Add("PDF Document", [".pdf"]);

            if (Window?.Handler?.PlatformView is Microsoft.UI.Xaml.Window win)
            {
                var hwnd = WinRT.Interop.WindowNative.GetWindowHandle(win);
                WinRT.Interop.InitializeWithWindow.Initialize(picker, hwnd);
            }

            var file = await picker.PickSaveFileAsync();
            if (file is null)
                return;

            var bytes = await File.ReadAllBytesAsync(_currentFilePath);
            await Windows.Storage.FileIO.WriteBytesAsync(file, bytes);
            ShowStatus($"Saved PDF to: {file.Path}");
#else
            await Share.Default.RequestAsync(new ShareFileRequest
            {
                Title = "Save PDF",
                File = new ShareFile(_currentFilePath)
            });
#endif
        }
        catch (Exception ex)
        {
            ShowStatus($"Save failed: {ex.Message}");
        }
    }

    private async void OnPrintClicked(object? sender, EventArgs e)
        => await PrintCurrentPdfAsync();

    private async Task PrintCurrentPdfAsync()
    {
        if (!File.Exists(_currentFilePath))
        {
            ShowStatus("PDF file not found for printing.");
            return;
        }

        try
        {
#if WINDOWS
            if (PdfWebView.Handler?.PlatformView is Microsoft.UI.Xaml.Controls.WebView2 webView2)
            {
                await webView2.EnsureCoreWebView2Async();
                webView2.CoreWebView2.ShowPrintUI(Microsoft.Web.WebView2.Core.CoreWebView2PrintDialogKind.Browser);
                return;
            }

            var info = new System.Diagnostics.ProcessStartInfo
            {
                FileName = _currentFilePath,
                Verb = "print",
                UseShellExecute = true,
                CreateNoWindow = true,
                WindowStyle = System.Diagnostics.ProcessWindowStyle.Hidden
            };
            System.Diagnostics.Process.Start(info);
            ShowStatus("Sent PDF to printer.");
#else
            await Share.Default.RequestAsync(new ShareFileRequest
            {
                Title = "Print PDF",
                File = new ShareFile(_currentFilePath)
            });
#endif
        }
        catch (Exception ex)
        {
            ShowStatus($"Could not open print dialog: {ex.Message}");
        }
    }

    private async void OnSendWhatsAppClicked(object? sender, EventArgs e)
    {
        if (!File.Exists(_currentFilePath))
        {
            ShowStatus("PDF file not found to share.");
            return;
        }

        var phone = _customerPhone;
        if (string.IsNullOrWhiteSpace(phone))
        {
            var entered = await DisplayPromptAsync(
                "Send PDF on WhatsApp",
                "Enter customer's 10-digit WhatsApp mobile number (or leave blank to select contact in WhatsApp):",
                accept: "Open WhatsApp",
                cancel: "Cancel",
                placeholder: "e.g. 9876543210",
                initialValue: string.Empty,
                keyboard: Keyboard.Telephone);

            if (entered is null)
                return;

            phone = entered.Trim();
            _customerPhone = phone;
        }

        try
        {
#if WINDOWS
            // Put the actual PDF file on the Windows clipboard so Ctrl+V in WhatsApp attaches it immediately
            var storageFile = await Windows.Storage.StorageFile.GetFileFromPathAsync(_currentFilePath);
            var dataPackage = new Windows.ApplicationModel.DataTransfer.DataPackage();
            dataPackage.SetStorageItems([storageFile]);
            Windows.ApplicationModel.DataTransfer.Clipboard.SetContent(dataPackage);

            var message = string.IsNullOrWhiteSpace(_request.WhatsAppMessage)
                ? $"Hello from {_session.BusinessName}! Please find attached your bill PDF ({Path.GetFileName(_currentFilePath)})."
                : _request.WhatsAppMessage;

            var desktopUrl = WhatsAppShareHelper.BuildWhatsAppUrl(phone, message, useDesktopProtocol: true);
            var openedDesktop = false;
            try
            {
                openedDesktop = await Launcher.Default.OpenAsync(new Uri(desktopUrl));
            }
            catch
            {
                openedDesktop = false;
            }

            if (!openedDesktop)
            {
                var webUrl = WhatsAppShareHelper.BuildWhatsAppUrl(phone, message, useDesktopProtocol: false);
                await Launcher.Default.OpenAsync(new Uri(webUrl));
            }

            ShowStatus("PDF copied to clipboard! Press Ctrl+V in WhatsApp to attach & send the PDF.");
#else
            await Share.Default.RequestAsync(new ShareFileRequest
            {
                Title = $"Send {Path.GetFileName(_currentFilePath)} on WhatsApp",
                File = new ShareFile(_currentFilePath)
            });
#endif
        }
        catch (Exception ex)
        {
            ShowStatus($"Could not launch WhatsApp: {ex.Message}");
        }
    }

    private async void OnShareFileClicked(object? sender, EventArgs e)
    {
        if (!File.Exists(_currentFilePath))
        {
            ShowStatus("PDF file not found.");
            return;
        }

        try
        {
            await Share.Default.RequestAsync(new ShareFileRequest
            {
                Title = Path.GetFileName(_currentFilePath),
                File = new ShareFile(_currentFilePath)
            });
        }
        catch (Exception ex)
        {
            ShowStatus($"Share failed: {ex.Message}");
        }
    }

    private async void OnCloseClicked(object? sender, EventArgs e)
    {
        await Navigation.PopModalAsync();
    }

    private void OnDismissStatusClicked(object? sender, EventArgs e)
    {
        StatusBanner.IsVisible = false;
    }

    private void ShowStatus(string message)
    {
        StatusLabel.Text = message;
        StatusBanner.IsVisible = true;
    }
}
