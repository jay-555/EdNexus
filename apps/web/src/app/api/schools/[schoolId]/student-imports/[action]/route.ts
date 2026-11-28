const maxBytes = 256_000;
const headers = { "Cache-Control": "no-store" };

export async function POST(
  request: Request,
  { params }: { params: Promise<{ schoolId: string; action: string }> },
) {
  const { schoolId, action } = await params;
  if (!/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(schoolId) || !["preview", "commit"].includes(action)) {
    return Response.json({ error: "Import route not found." }, { status: 404, headers });
  }

  const authorization = request.headers.get("authorization");
  if (!authorization || !/^Bearer [^\s]+$/i.test(authorization)) {
    return Response.json({ error: "Sign in again." }, { status: 401, headers });
  }

  if (!request.body) {
    return Response.json({ error: "Choose a CSV file." }, { status: 400, headers });
  }

  const reader = request.body.getReader();
  const body = new Uint8Array(maxBytes);
  let size = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (size + value.length > maxBytes) {
        void reader.cancel().catch(() => {});
        return Response.json({ error: "The CSV exceeds 256 KB." }, { status: 413, headers });
      }
      body.set(value, size);
      size += value.length;
    }
  } catch {
    return Response.json({ error: "The upload could not be read." }, { status: 400, headers });
  } finally {
    reader.releaseLock();
  }

  try {
    const url = new URL(
      `/api/v1/schools/${schoolId}/student-imports/${action}`,
      process.env.EDNEXUS_API_URL ?? "http://localhost:5080",
    );
    const response = await fetch(url, {
      method: "POST",
      headers: { Authorization: authorization, "Content-Type": "text/csv" },
      body: body.subarray(0, size),
      cache: "no-store",
      redirect: "error",
      signal: AbortSignal.timeout(15000),
    });
    if (response.ok || response.status === 400) {
      return Response.json(await response.json(), { status: response.status, headers });
    }

    const errors: Record<number, string> = {
      401: "Sign in again.",
      403: "You do not have permission to import for this school.",
      413: "The CSV exceeds the upload limit.",
    };
    if (errors[response.status]) {
      return Response.json({ error: errors[response.status] }, { status: response.status, headers });
    }
  } catch {
    // Treat a malformed or unavailable upstream response as a retryable error.
  }

  return Response.json({ error: "Roster import is unavailable. Try again." }, { status: 502, headers });
}
