using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;

namespace EdNexus.Api.Payments;

public static class RazorpaySandboxCheckout
{
    public static void MapRazorpaySandboxCheckout(this WebApplication app) =>
        app.MapPost("/api/v1/schools/{schoolId:guid}/invoices/{invoiceId:guid}/sandbox-checkout", CreateAsync);

    private static async Task<IResult> CreateAsync(
        Guid schoolId, Guid invoiceId, CheckoutRequest input, HttpRequest request,
        IConfiguration configuration, IHttpClientFactory clients, CancellationToken cancellationToken)
    {
        request.HttpContext.Response.Headers.CacheControl = "no-store";
        if (!AuthenticationHeaderValue.TryParse(request.Headers.Authorization.ToString(), out var authorization)
            || !authorization.Scheme.Equals("Bearer", StringComparison.OrdinalIgnoreCase)
            || string.IsNullOrWhiteSpace(authorization.Parameter)) return Results.Unauthorized();
        if (input.RequestId == Guid.Empty) return Results.BadRequest();

        var keyId = configuration["RazorpaySandbox:KeyId"];
        var keySecret = configuration["RazorpaySandbox:KeySecret"];
        var projectSecret = configuration["RazorpaySandbox:SupabaseSecretKey"];
        var publishableKey = configuration["Supabase:PublishableKey"];
        if (keyId is null || !keyId.StartsWith("rzp_test_", StringComparison.Ordinal)
            || string.IsNullOrWhiteSpace(keySecret)
            || projectSecret is null || !projectSecret.StartsWith("sb_secret_", StringComparison.Ordinal)
            || string.IsNullOrWhiteSpace(publishableKey)
            || !Uri.TryCreate(configuration["Supabase:Url"], UriKind.Absolute, out var projectUrl)
            || projectUrl.Scheme != Uri.UriSchemeHttps)
        {
            return Results.StatusCode(503);
        }

        try
        {
            using var auth = clients.CreateClient("Supabase");
            auth.BaseAddress = projectUrl;
            auth.DefaultRequestHeaders.Authorization = authorization;
            auth.DefaultRequestHeaders.Add("apikey", publishableKey);
            using var identity = await auth.GetAsync("/auth/v1/user", cancellationToken);
            if (identity.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                return Results.Unauthorized();
            if (!identity.IsSuccessStatusCode) return Results.StatusCode(503);
            var actor = await identity.Content.ReadFromJsonAsync<AuthUser>(cancellationToken);
            if (actor is null || actor.Id == Guid.Empty) return Results.StatusCode(503);

            using var database = clients.CreateClient("Supabase");
            database.BaseAddress = projectUrl;
            database.DefaultRequestHeaders.Add("apikey", projectSecret);
            using var reservation = await database.PostAsJsonAsync("/rest/v1/rpc/reserve_sandbox_checkout", new
            {
                actor_id = actor.Id, school_id_arg = schoolId, invoice_id_arg = invoiceId, request_id_arg = input.RequestId,
            }, cancellationToken);
            if (!reservation.IsSuccessStatusCode) return Results.StatusCode(503);
            var checkout = await reservation.Content.ReadFromJsonAsync<CheckoutReservation>(cancellationToken);
            if (checkout is null) return Results.StatusCode(503);

            switch (checkout.Status)
            {
                case "denied": return Results.StatusCode(403);
                case "pending": return Results.Conflict(new { error = "This checkout is pending reconciliation. Reuse its request ID." });
                case "no_balance": return Results.Conflict(new { error = "No outstanding balance." });
                case "existing" when !string.IsNullOrWhiteSpace(checkout.OrderId):
                    return Checkout(checkout.OrderId, checkout.Amount, keyId);
                case "reserved" when checkout.Id != Guid.Empty && checkout.Amount > 0:
                    break;
                default: return Results.StatusCode(503);
            }

            using var provider = clients.CreateClient("RazorpaySandbox");
            provider.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Basic",
                Convert.ToBase64String(Encoding.UTF8.GetBytes($"{keyId}:{keySecret}")));
            using var created = await provider.PostAsJsonAsync("v1/orders", new
            {
                amount = checkout.Amount, currency = "INR", receipt = checkout.Id.ToString("N"), partial_payment = false,
            }, cancellationToken);
            if (!created.IsSuccessStatusCode) return Results.StatusCode(503);

            return await AttachProviderOrderAsync(created, database, checkout, schoolId, keyId, cancellationToken);
        }
        catch (Exception error) when (error is HttpRequestException or JsonException
            || error is OperationCanceledException && !cancellationToken.IsCancellationRequested)
        {
            return Results.StatusCode(503);
        }
    }

    private static async Task<IResult> AttachProviderOrderAsync(
        HttpResponseMessage response, HttpClient database, CheckoutReservation checkout,
        Guid schoolId, string keyId, CancellationToken cancellationToken)
    {
        var order = await response.Content.ReadFromJsonAsync<ProviderOrder>(cancellationToken);
        if (order is null || string.IsNullOrWhiteSpace(order.Id) || order.Amount != checkout.Amount || order.Currency != "INR")
            return Results.StatusCode(503);

        using var attached = await database.PostAsJsonAsync("/rest/v1/rpc/attach_sandbox_provider_order", new
        {
            school_id_arg = schoolId, checkout_id = checkout.Id, provider_id = order.Id,
        }, cancellationToken);

        if (!attached.IsSuccessStatusCode || !await attached.Content.ReadFromJsonAsync<bool>(cancellationToken))
            return Results.StatusCode(503);

        return Checkout(order.Id, checkout.Amount, keyId);
    }

    private static IResult Checkout(string orderId, long amount, string keyId) =>
        Results.Ok(new { orderId, amount, currency = "INR", keyId });

    public sealed record CheckoutRequest(Guid RequestId);
    private sealed record AuthUser(Guid Id);
    private sealed record CheckoutReservation(string Status, Guid Id, long Amount, string? OrderId);
    private sealed record ProviderOrder(string Id, long Amount, string Currency);
}
