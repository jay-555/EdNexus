# EdNexus

Phase 1 starter for the school management pilot. Use Node.js 24 and the .NET 10 SDK.

## Run locally

Open separate terminals from the repository root.

```bash
dotnet run --project src/EdNexus.Api -- --urls http://localhost:5080
```

```bash
cd apps/web
npm ci
npm run dev
```

Open http://localhost:3000 for the web app and http://localhost:5080/health/live for the API health endpoint. The health endpoint checks process liveness.

## Phase 1 progress

- EN-01 · Confirm pilot workflows using [the discovery worksheet](docs/pilot-discovery.md).
- EN-02 · Web and API skeletons and GitHub Actions workflow are drafted. Staging requires a hosting destination, separate test database and deployment credentials.
- EN-03 · Next code slice is school membership and authorization, followed by database tenant isolation tests. Use synthetic data until these pass.

## School membership (EN-03)

Apply `supabase/migrations/20261128120000_school_memberships.sql` to a development Supabase project. Keep `ednexus` outside the schemas exposed by the Data API. Provision schools and memberships via a database administrator using Supabase Auth user UUIDs. The app only reads membership in this slice.

Set `Supabase__Url` to the project URL and `Supabase__PublishableKey` to its publishable or legacy anon key before starting the API. Send a signed-in user's Supabase access token as `Authorization: Bearer <access-token>` to `GET /api/v1/me`. The API checks the token with Supabase Auth and queries memberships using that same user token. A valid user with zero memberships receives an empty list.

Run `supabase/tests/school_memberships.sql` as a database admin against the migrated development database with psql and `-v ON_ERROR_STOP=1`. The test rolls back its fixtures.
