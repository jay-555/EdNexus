using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace EdNexus.Api.Identity;

public static class SchoolAccessEndpoints
{
    public static void MapSchoolAccess(this WebApplication app)
    {
        app.MapGet("/api/v1/me", GetMeAsync);
    }

    private static async Task<IResult> GetMeAsync(
        HttpRequest request,
        IConfiguration configuration,
        IHttpClientFactory httpClientFactory,
        CancellationToken cancellationToken)
    {
        if (!AuthenticationHeaderValue.TryParse(request.Headers.Authorization.ToString(), out var authorization)
            || !authorization.Scheme.Equals("Bearer", StringComparison.OrdinalIgnoreCase)
            || string.IsNullOrWhiteSpace(authorization.Parameter))
        {
            return Results.Unauthorized();
        }

        var url = configuration["Supabase:Url"];
        var key = configuration["Supabase:PublishableKey"];
        if (!Uri.TryCreate(url, UriKind.Absolute, out var projectUri)
            || (projectUri.Scheme != Uri.UriSchemeHttps && !(projectUri.IsLoopback && projectUri.Scheme == Uri.UriSchemeHttp))
            || string.IsNullOrWhiteSpace(key))
        {
            return Results.Problem(statusCode: 503, title: "School access is not configured.");
        }

        using var client = httpClientFactory.CreateClient("Supabase");
        client.BaseAddress = projectUri;
        client.DefaultRequestHeaders.Authorization = authorization;
        client.DefaultRequestHeaders.Add("apikey", key);

        try
        {
            using var identityResponse = await client.GetAsync("/auth/v1/user", cancellationToken);
            if (identityResponse.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                return Results.Unauthorized();
            if (!identityResponse.IsSuccessStatusCode)
                return UpstreamUnavailable();

            var user = await identityResponse.Content.ReadFromJsonAsync<SupabaseUser>(cancellationToken);
            if (user is null || user.Id == Guid.Empty)
                return UpstreamUnavailable();

            using var membershipResponse = await client.PostAsJsonAsync(
                "/rest/v1/rpc/get_my_school_memberships", new { }, cancellationToken);
            if (membershipResponse.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                return Results.Unauthorized();
            if (!membershipResponse.IsSuccessStatusCode)
                return UpstreamUnavailable();

            var memberships = await membershipResponse.Content.ReadFromJsonAsync<SchoolMembership[]>(cancellationToken);
            return memberships is null
                ? UpstreamUnavailable()
                : Results.Ok(new { userId = user.Id, memberships });
        }
        catch (HttpRequestException)
        {
            return UpstreamUnavailable();
        }
        catch (JsonException)
        {
            return UpstreamUnavailable();
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            return UpstreamUnavailable();
        }
    }

    private static IResult UpstreamUnavailable() =>
        Results.Problem(statusCode: 502, title: "School access service unavailable.");

    private sealed record SupabaseUser(Guid Id);

    private sealed record SchoolMembership(
        [property: JsonPropertyName("school_id")] Guid SchoolId,
        [property: JsonPropertyName("school_name")] string SchoolName,
        string Role);
}
