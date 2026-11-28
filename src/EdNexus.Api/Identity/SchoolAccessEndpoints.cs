using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.VisualBasic.FileIO;

namespace EdNexus.Api.Identity;

public static class SchoolAccessEndpoints
{
    public static void MapSchoolAccess(this WebApplication app)
    {
        app.MapGet("/api/v1/me", GetMeAsync);
        app.MapGet("/api/v1/schools/{schoolId:guid}/students", GetStudentsAsync);
        app.MapPost("/api/v1/schools/{schoolId:guid}/student-imports/{action}", ImportStudentsAsync);
        const string guardianLinks = "/api/v1/schools/{schoolId:guid}/students/{studentId:guid}/guardians";
        app.MapGet(guardianLinks, ManageGuardiansAsync);
        app.MapMethods(guardianLinks + "/{guardianId:guid}", ["PUT", "DELETE"], ManageGuardiansAsync);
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
                : Results.Ok(new
                {
                    userId = user.Id,
                    memberships = memberships.Select(membership => new
                    {
                        membership.SchoolId,
                        membership.SchoolName,
                        membership.Role,
                    }),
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

    private static async Task<IResult> ImportStudentsAsync(
        Guid schoolId,
        string action,
        HttpRequest request,
        IConfiguration configuration,
        IHttpClientFactory httpClientFactory,
        CancellationToken cancellationToken)
    {
        if (action is not ("preview" or "commit")) return Results.NotFound();
        var (client, error) = CreateSupabaseClient(request, configuration, httpClientFactory);
        if (client is null) return error!;
        using var supabase = client;
        request.HttpContext.Response.Headers.CacheControl = "no-store";

        const int maxCharacters = 256_000;
        using var reader = new StreamReader(request.Body);
        var buffer = new char[maxCharacters + 1];
        var length = await reader.ReadBlockAsync(buffer.AsMemory(), cancellationToken);
        if (length > maxCharacters) return Results.StatusCode(413);

        using var csv = new TextFieldParser(new StringReader(new string(buffer, 0, length)));
        csv.SetDelimiters(",");
        csv.HasFieldsEnclosedInQuotes = true;
        var rows = new List<ImportRow>();
        try
        {
            string[] expectedHeader = ["admission_number", "display_name", "grade", "section"];
            if (csv.ReadFields() is not { } header || !header.SequenceEqual(expectedHeader))
                return Results.BadRequest(new { error = "Expected header: admission_number,display_name,grade,section." });

            while (!csv.EndOfData)
            {
                var fields = csv.ReadFields();
                if (fields is not { Length: 4 })
                    return Results.BadRequest(new { error = "Expected four columns.", row = rows.Count + 2 });
                if (rows.Count == 500)
                    return Results.BadRequest(new { error = "Import at most 500 students at a time." });

                rows.Add(new ImportRow(fields[0], fields[1], fields[2], fields[3]));
            }
        }
        catch (MalformedLineException)
        {
            return Results.BadRequest(new { error = "Malformed CSV record.", row = rows.Count + 2 });
        }

        if (rows.Count == 0) return Results.BadRequest(new { error = "Include at least one student." });
        try
        {
            using var response = await supabase.PostAsJsonAsync("/rest/v1/rpc/import_school_roster", new
            {
                target_school_id = schoolId,
                rows,
                apply_changes = action == "commit",
            }, cancellationToken);

            if (response.StatusCode == HttpStatusCode.Unauthorized) return Results.Unauthorized();
            if (response.StatusCode == HttpStatusCode.Forbidden) return Results.StatusCode(403);
            if (!response.IsSuccessStatusCode) return UpstreamUnavailable();

            var result = await response.Content.ReadFromJsonAsync<JsonElement>(cancellationToken);
            return Results.Ok(result);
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

    private static async Task<IResult> ManageGuardiansAsync(
        Guid schoolId,
        Guid studentId,
        Guid? guardianId,
        HttpRequest request,
        IConfiguration configuration,
        IHttpClientFactory httpClientFactory,
        CancellationToken cancellationToken)
    {
        request.HttpContext.Response.Headers.CacheControl = "no-store";
        var (client, error) = CreateSupabaseClient(request, configuration, httpClientFactory);
        if (client is null) return error!;
        using var supabase = client;

        var operation = request.Method switch
        {
            "PUT" => "link",
            "DELETE" => "unlink",
            _ => "list",
        };

        try
        {
            using var response = await supabase.PostAsJsonAsync("/rest/v1/rpc/manage_guardian_links", new
            {
                target_school_id = schoolId,
                target_student_id = studentId,
                target_guardian_user_id = guardianId,
                operation,
            }, cancellationToken);

            if (response.StatusCode == HttpStatusCode.Unauthorized) return Results.Unauthorized();
            if (response.StatusCode == HttpStatusCode.Forbidden) return Results.StatusCode(403);
            if (!response.IsSuccessStatusCode) return UpstreamUnavailable();

            var result = await response.Content.ReadFromJsonAsync<GuardianLinkResult>(cancellationToken);
            return result?.Status switch
            {
                "ok" => Results.Ok(new { guardians = result.Guardians }),
                "student_not_found" => Results.NotFound(new { error = "Student not found in this school." }),
                "guardian_not_found" => Results.NotFound(new { error = "Guardian membership not found in this school." }),
                _ => UpstreamUnavailable(),
            };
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

    private sealed record GuardianLinkResult(string Status, JsonElement Guardians);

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

    private sealed record ImportRow(
        [property: JsonPropertyName("admission_number")] string AdmissionNumber,
        [property: JsonPropertyName("display_name")] string DisplayName,
        string Grade,
        string Section);

    private sealed record RosterStudent(
        Guid Id,
        [property: JsonPropertyName("admission_number")] string AdmissionNumber,
        [property: JsonPropertyName("display_name")] string DisplayName);

    private sealed record SchoolMembership(
        [property: JsonPropertyName("school_id")] Guid SchoolId,
        [property: JsonPropertyName("school_name")] string SchoolName,
        string Role);
}
