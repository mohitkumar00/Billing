namespace BillMate.AdminWeb.Services;

public sealed class AdminAuthState
{
    public string? AccessToken { get; private set; }
    public string? Email { get; private set; }
    public bool IsAuthenticated => !string.IsNullOrWhiteSpace(AccessToken);

    public void SetSession(string email, string accessToken)
    {
        Email = email;
        AccessToken = accessToken;
    }

    public void Clear()
    {
        Email = null;
        AccessToken = null;
    }
}
