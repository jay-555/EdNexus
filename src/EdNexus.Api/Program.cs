using EdNexus.Api.Payments;
using EdNexus.Api.Identity;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddHealthChecks();
builder.Services.AddHttpClient("Supabase", client => client.Timeout = TimeSpan.FromSeconds(10))
    .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });

var app = builder.Build();
app.MapHealthChecks("/health/live");
app.MapSchoolAccess();
app.MapRazorpaySandboxWebhook();
app.Run();
