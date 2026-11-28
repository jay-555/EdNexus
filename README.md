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
