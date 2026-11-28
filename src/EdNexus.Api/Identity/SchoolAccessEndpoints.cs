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
        app.MapGet("/api/v1/schools/{schoolId:guid}/students", GetStudentsAsync);
    }

    private static async Task<IResult> GetMeAsync(
        HttpRequest request,
        IConfiguration configuration,
        IHttpClientFactory httpClientFactory,
        CancellationToken cancellationToken)
    {
        var (client, error) = CreateSupabaseClient(request, configuration, httpClientFactory);
        if (client is null) return error!;

        using var supabase = client;
        try
        {
            using var identityResponse = await supabase.GetAsync("/auth/v1/user", cancellationToken);
            if (identityResponse.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                return Results.Unauthorized();
            if (!identityResponse.IsSuccessStatusCode)
                return UpstreamUnavailable();

            var user = await identityResponse.Content.ReadFromJsonAsync<SupabaseUser>(cancellationToken);
            if (user is null || user.Id == Guid.Empty)
                return UpstreamUnavailable();

            using var membershipResponse = await supabase.PostAsJsonAsync(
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

    private static async Task<IResult> GetStudentsAsync(
        Guid schoolId,
        string? after,
        int? limit,
        HttpRequest request,
        IConfiguration configuration,
        IHttpClientFactory httpClientFactory,
        CancellationToken cancellationToken)
    {
        var (client, error) = CreateSupabaseClient(request, configuration, httpClientFactory);
        if (client is null) return error!;

        using var supabase = client;
        request.HttpContext.Response.Headers.CacheControl = "no-store";
        var pageSize = limit ?? 50;
        if (pageSize is < 1 or > 100)
            return Results.BadRequest(new { error = "Limit must be between 1 and 100." });

        try
        {
            using var response = await supabase.PostAsJsonAsync("/rest/v1/rpc/list_roster_students", new
            {
                target_school_id = schoolId,
                after_admission_number = after,
                page_size = pageSize,
            }, cancellationToken);

            if (response.StatusCode == HttpStatusCode.Unauthorized) return Results.Unauthorized();
            if (response.StatusCode == HttpStatusCode.Forbidden) return Results.StatusCode(403);
            if (!response.IsSuccessStatusCode) return UpstreamUnavailable();

            var students = await response.Content.ReadFromJsonAsync<RosterStudent[]>(cancellationToken);
            if (students is null) return UpstreamUnavailable();

            return Results.Ok(new
            {
                students = students.Select(student => new { student.Id, student.AdmissionNumber, student.DisplayName }),
                nextAfter = students.Length == pageSize ? students[^1].AdmissionNumber : null,
            });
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

    private static (HttpClient? Client, IResult? Error) CreateSupabaseClient(
        HttpRequest request, IConfiguration configuration, IHttpClientFactory httpClientFactory)
    {
        if (!AuthenticationHeaderValue.TryParse(request.Headers.Authorization.ToString(), out var authorization)
            || !authorization.Scheme.Equals("Bearer", StringComparison.OrdinalIgnoreCase)
            || string.IsNullOrWhiteSpace(authorization.Parameter))
        {
            return (null, Results.Unauthorized());
        }

        var url = configuration["Supabase:Url"];
        var key = configuration["Supabase:PublishableKey"];
        if (!Uri.TryCreate(url, UriKind.Absolute, out var projectUri)
            || (projectUri.Scheme != Uri.UriSchemeHttps && !(projectUri.IsLoopback && projectUri.Scheme == Uri.UriSchemeHttp))
            || string.IsNullOrWhiteSpace(key))
        {
            return (null, Results.Problem(statusCode: 503, title: "School access is not configured."));
        }

        var client = httpClientFactory.CreateClient("Supabase");
        client.BaseAddress = projectUri;
        client.DefaultRequestHeaders.Authorization = authorization;
        client.DefaultRequestHeaders.Add("apikey", key);

        return (client, null);
    }

    private static IResult UpstreamUnavailable() =>
        Results.Problem(statusCode: 502, title: "School access service unavailable.");

    private sealed record SupabaseUser(Guid Id);

    private sealed record RosterStudent(
        Guid Id,
        [property: JsonPropertyName("admission_number")] string AdmissionNumber,
        [property: JsonPropertyName("display_name")] string DisplayName);

    private sealed record SchoolMembership(
        [property: JsonPropertyName("school_id")] Guid SchoolId,
        [property: JsonPropertyName("school_name")] string SchoolName,
        string Role);
}
