const headers = { "Cache-Control": "no-store" };
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;

async function forward(request: Request) {
  const authorization = request.headers.get("authorization");
  if (!authorization || !/^Bearer [^\s]+$/i.test(authorization)) {
    return Response.json({ error: "Sign in again." }, { status: 401, headers });
  }

  const { searchParams } = new URL(request.url);
  const schoolId = searchParams.get("schoolId") ?? "";
  const studentId = searchParams.get("studentId") ?? "";
  const guardianId = searchParams.get("guardianId") ?? "";
  const isList = request.method === "GET";
  if (!uuid.test(schoolId) || !uuid.test(studentId) || (!isList && !uuid.test(guardianId))) {
    return Response.json({ error: "Enter valid student and guardian IDs." }, { status: 400, headers });
  }

  try {
    const path = `/api/v1/schools/${schoolId}/students/${studentId}/guardians`;
    const url = new URL(isList ? path : `${path}/${guardianId}`,
      process.env.EDNEXUS_API_URL ?? "http://localhost:5080");
    const response = await fetch(url, {
      method: request.method,
      headers: { Authorization: authorization },
      cache: "no-store",
      redirect: "error",
      signal: AbortSignal.timeout(15000),
    });
    if (response.ok || response.status === 404) {
      return Response.json(await response.json(), { status: response.status, headers });
    }
    if (response.status === 401 || response.status === 403) {
      return Response.json({
        error: response.status === 401 ? "Sign in again." : "School administrator access is required.",
      }, { status: response.status, headers });
    }
  } catch {
    // Treat failed requests and malformed upstream responses consistently.
  }
  return Response.json({ error: "Guardian links are unavailable. Try again." }, { status: 502, headers });
}

export { forward as GET, forward as PUT, forward as DELETE };
