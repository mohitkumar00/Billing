using BillMate.App.Views;
using BillMate.ClientCore.Api;
using BillMate.ClientCore.Services;

namespace BillMate.App.Services;

public sealed class MauiPdfViewerService : IPdfViewerService
{
    private readonly IBillMateApi _api;
    private readonly ClientSessionState _session;

    public MauiPdfViewerService(IBillMateApi api, ClientSessionState session)
    {
        _api = api;
        _session = session;
    }

    public Task<bool> OpenPdfAsync(PdfDocumentRequest request, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(request.FilePath) || !File.Exists(request.FilePath))
            return Task.FromResult(false);

        return MainThread.InvokeOnMainThreadAsync(async () =>
        {
            var nav = Shell.Current?.Navigation
                ?? Microsoft.Maui.Controls.Application.Current?.Windows.FirstOrDefault()?.Page?.Navigation;

            if (nav is null)
                return false;

            var page = new PdfViewerPage(request, _api, _session);
            await nav.PushModalAsync(page);
            return true;
        });
    }
}
