using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace EdNexus.Api.Payments;

public static class RazorpaySandboxWebhook
{
    public static void MapRazorpaySandboxWebhook(this WebApplication app) =>
        app.MapPost("/api/v1/webhooks/razorpay/test", ReceiveAsync);

    private static async Task<IResult> ReceiveAsync(
        HttpRequest request, IConfiguration configuration, IHttpClientFactory clients, CancellationToken cancellationToken)
    {
        var webhookSecret = configuration["RazorpaySandbox:WebhookSecret"];
        var apiKey = configuration["RazorpaySandbox:SupabaseSecretKey"];
        if (string.IsNullOrWhiteSpace(webhookSecret)
            || apiKey is null || !apiKey.StartsWith("sb_secret_", StringComparison.Ordinal)
            || !Uri.TryCreate(configuration["Supabase:Url"], UriKind.Absolute, out var projectUrl)
            || projectUrl.Scheme != Uri.UriSchemeHttps)
        {
            return Results.StatusCode(503);
        }

        var signature = request.Headers["X-Razorpay-Signature"].ToString();
        if (signature.Length != 64) return Results.Unauthorized();
        byte[] expected;
        try { expected = Convert.FromHexString(signature); }
        catch (FormatException) { return Results.Unauthorized(); }

        const int maxBodySize = 256 * 1024;
        var buffer = new byte[maxBodySize + 1];
        var count = await request.Body.ReadAtLeastAsync(buffer, buffer.Length, false, cancellationToken);
        if (count > maxBodySize) return Results.StatusCode(413);

        var body = buffer.AsMemory(0, count);
        var actual = HMACSHA256.HashData(Encoding.UTF8.GetBytes(webhookSecret), body.Span);
        if (!CryptographicOperations.FixedTimeEquals(actual, expected)) return Results.Unauthorized();

        try
        {
            using var document = JsonDocument.Parse(body);
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object
                || !root.TryGetProperty("event", out var eventType)
                || eventType.ValueKind != JsonValueKind.String)
            {
                return Results.BadRequest();
            }

            if (eventType.GetString() != "order.paid") return Results.NoContent();

            var eventId = request.Headers["X-Razorpay-Event-Id"].ToString();
            var order = root.GetProperty("payload").GetProperty("order").GetProperty("entity");
            var orderId = order.GetProperty("id").GetString();
            var currency = order.GetProperty("currency").GetString();
            var paid = order.GetProperty("amount_paid").GetInt64();

            if (string.IsNullOrWhiteSpace(eventId) || eventId.Length > 200
                || string.IsNullOrWhiteSpace(orderId) || orderId.Length > 200
                || currency != "INR" || paid <= 0 || order.GetProperty("status").GetString() != "paid")
            {
                return Results.BadRequest();
            }

            return await RecordAsync(projectUrl, apiKey, eventId, orderId, currency, paid, clients, cancellationToken);
        }
        catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException or FormatException)
        {
            return Results.BadRequest();
        }
    }

    private static async Task<IResult> RecordAsync(
        Uri projectUrl, string apiKey, string eventId, string orderId, string currency, long paid,
        IHttpClientFactory clients, CancellationToken cancellationToken)
    {
        using var client = clients.CreateClient("Supabase");
        client.BaseAddress = projectUrl;
        client.DefaultRequestHeaders.Add("apikey", apiKey);

        try
        {
            using var response = await client.PostAsJsonAsync("/rest/v1/rpc/record_sandbox_order_paid",
                new { event_id = eventId, order_id = orderId, paid_amount_paise = paid, paid_currency = currency },
                cancellationToken);

            if (!response.IsSuccessStatusCode) return Results.StatusCode(503);

            return await response.Content.ReadFromJsonAsync<string>(cancellationToken) switch
            {
                "recorded" or "duplicate" => Results.NoContent(),
                "invalid" => Results.UnprocessableEntity(),
                _ => Results.StatusCode(503),
            };
        }
        catch (Exception error) when (error is HttpRequestException or JsonException
            || error is OperationCanceledException && !cancellationToken.IsCancellationRequested)
        {
            return Results.StatusCode(503);
        }
    }
}
