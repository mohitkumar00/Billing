using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Text;
using BillMate.Application.Features.Backup;
using BillMate.ClientCore.Api;

namespace BillMate.ClientCore.Services;

public interface IDriveOAuthService
{
    Task ConnectAsync(IBillMateApi api, CancellationToken ct = default);
}

public sealed class LoopbackDriveOAuthService : IDriveOAuthService
{
    public async Task ConnectAsync(IBillMateApi api, CancellationToken ct = default)
    {
        var port = GetAvailablePort();
        var redirectUri = $"http://127.0.0.1:{port}/gdrive-callback/";

        var auth = await api.GetDriveAuthUrlAsync(redirectUri, ct);

        if (!Uri.TryCreate(auth.AuthUrl, UriKind.Absolute, out var authUri) || authUri.Scheme != Uri.UriSchemeHttps)
            throw new InvalidOperationException("OAuth authorization URL must use HTTPS.");

        using var listener = new HttpListener();
        listener.Prefixes.Add(redirectUri);
        listener.Start();

        Process.Start(new ProcessStartInfo(authUri.ToString()) { UseShellExecute = true });

        using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeoutCts.CancelAfter(TimeSpan.FromMinutes(3));

        var contextTask = listener.GetContextAsync();
        var completedTask = await Task.WhenAny(contextTask, Task.Delay(Timeout.Infinite, timeoutCts.Token));
        if (completedTask != contextTask)
        {
            listener.Stop();
            throw new OperationCanceledException("Google Drive sign-in timed out or was cancelled.", timeoutCts.Token);
        }

        var context = await contextTask;
        var query = context.Request.QueryString;
        var error = query["error"];
        var state = query["state"];
        var code = query["code"];

        if (!string.IsNullOrWhiteSpace(error))
        {
            await WriteHtmlResponseAsync(context.Response, "<h2>Google Drive connection cancelled</h2><p>You can close this window and return to BillMate.</p>", 400);
            throw new InvalidOperationException($"Google Drive authorization failed: {error}");
        }

        if (!string.Equals(state, auth.State, StringComparison.Ordinal) || string.IsNullOrWhiteSpace(code))
        {
            await WriteHtmlResponseAsync(context.Response, "<h2>Invalid authorization response</h2><p>State mismatch or missing code. Please try again in BillMate.</p>", 400);
            throw new InvalidOperationException("Invalid Google OAuth state or missing authorization code.");
        }

        await api.CompleteDriveAuthAsync(new CompleteDriveAuthCommand(code, auth.CodeVerifier, redirectUri), ct);
        await WriteHtmlResponseAsync(context.Response, "<h2>Google Drive Connected!</h2><p>You can close this browser tab and return to BillMate.</p>", 200);
    }

    private static int GetAvailablePort()
    {
        using var tcp = new TcpListener(IPAddress.Loopback, 0);
        tcp.Start();
        var port = ((IPEndPoint)tcp.LocalEndpoint).Port;
        tcp.Stop();
        return port;
    }

    private static async Task WriteHtmlResponseAsync(HttpListenerResponse response, string html, int statusCode)
    {
        response.StatusCode = statusCode;
        response.ContentType = "text/html; charset=utf-8";
        var bytes = Encoding.UTF8.GetBytes($"<!doctype html><html><body style='font-family:sans-serif;padding:24px'>{html}</body></html>");
        response.ContentLength64 = bytes.Length;
        await response.OutputStream.WriteAsync(bytes);
        response.Close();
    }
}
