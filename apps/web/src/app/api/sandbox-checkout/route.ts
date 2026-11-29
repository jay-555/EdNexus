const headers = { "Cache-Control": "no-store" };
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;

export async function POST(request: Request) {
  if (process.env.NEXT_PUBLIC_ENABLE_SANDBOX_CHECKOUT !== "true") {
    return Response.json({ error: "Test checkout is disabled." }, { status: 404, headers });
  }

  const authorization = request.headers.get("authorization");
  if (!authorization || !/^Bearer [^\s]+$/i.test(authorization)) {
    return Response.json({ error: "Sign in again." }, { status: 401, headers });
  }

  const params = new URL(request.url).searchParams;
  const school = params.get("schoolId") ?? "";
  const invoice = params.get("invoiceId") ?? "";
  const requestId = params.get("requestId") ?? "";
  if (![school, invoice, requestId].every(id => uuid.test(id))) {
    return Response.json({ error: "Invalid checkout request." }, { status: 400, headers });
  }

  try {
    const url = new URL(`/api/v1/schools/${school}/invoices/${invoice}/sandbox-checkout`,
      process.env.EDNEXUS_API_URL ?? "http://localhost:5080");
    const response = await fetch(url, {
      method: "POST",
      headers: { Authorization: authorization, "Content-Type": "application/json" },
      body: JSON.stringify({ requestId }),
      cache: "no-store",
      redirect: "error",
      signal: AbortSignal.timeout(25000),
    });
    if (response.ok || response.status === 409) {
      return Response.json(await response.json(), { status: response.status, headers });
    }
    if (response.status === 401 || response.status === 403) {
      return Response.json({
        error: response.status === 401 ? "Sign in again." : "Access to this invoice is denied.",
      }, { status: response.status, headers });
    }
  } catch {
    // The client keeps its request ID when the outcome is unknown.
  }
  return Response.json({ error: "Test checkout could not be confirmed. Retry with the same request." },
    { status: 503, headers });
}
