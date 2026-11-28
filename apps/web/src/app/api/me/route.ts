export async function GET(request: Request) {
  const authorization = request.headers.get("authorization");
  const headers = { "Cache-Control": "no-store" };

  if (!authorization || !/^Bearer [^\s]+$/i.test(authorization)) {
    return Response.json({ error: "Sign in required." }, { status: 401, headers });
  }

  try {
    const url = new URL("/api/v1/me", process.env.EDNEXUS_API_URL ?? "http://localhost:5080");
    const upstream = await fetch(url, {
      headers: { Authorization: authorization },
      cache: "no-store",
      redirect: "error",
      signal: AbortSignal.timeout(15000),
    });

    if (upstream.status === 401) {
      return Response.json({ error: "Sign in again." }, { status: 401, headers });
    }

    if (upstream.ok) {
      return Response.json(await upstream.json(), { headers });
    }
  } catch {
    // Network errors and invalid upstream responses use the same retryable status.
  }

  return Response.json({ error: "School access is unavailable." }, { status: 502, headers });
}
