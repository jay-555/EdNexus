import assert from "node:assert/strict";

function required(name) {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`Set ${name} for the staging rehearsal.`);
  return value;
}

function stagingOrigin(name) {
  const url = new URL(required(name));
  const local = ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
  if ((url.protocol !== "https:" && !(local && url.protocol === "http:"))
    || url.username || url.password || url.search || url.hash || url.pathname !== "/") {
    throw new Error(`${name} must be an HTTPS origin or a local HTTP origin.`);
  }
  return url;
}

async function check(label, origin, path, expectedStatus, options = {}, validate) {
  const response = await fetch(new URL(path, origin), {
    ...options,
    redirect: "error",
    signal: AbortSignal.timeout(15000),
  });
  assert.equal(response.status, expectedStatus, `${label}: unexpected HTTP status`);
  if (validate) assert.equal(await validate(response), true, `${label}: unexpected response`);
  if (!response.bodyUsed) await response.body?.cancel();
  console.log(`PASS ${label}`);
}

async function run() {
  const web = stagingOrigin("EDNEXUS_STAGING_WEB_URL");
  const api = stagingOrigin("EDNEXUS_STAGING_API_URL");
  const supabase = stagingOrigin("EDNEXUS_STAGING_SUPABASE_URL");
  const key = required("EDNEXUS_STAGING_SUPABASE_PUBLISHABLE_KEY");
  const adminToken = required("EDNEXUS_STAGING_ADMIN_TOKEN");
  const guardianToken = required("EDNEXUS_STAGING_GUARDIAN_TOKEN");
  const school = required("EDNEXUS_STAGING_SCHOOL_ID");
  const otherSchool = required("EDNEXUS_STAGING_OTHER_SCHOOL_ID");
  const child = required("EDNEXUS_STAGING_LINKED_CHILD_ID");
  const otherChild = required("EDNEXUS_STAGING_UNLINKED_CHILD_ID");
  const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;
  if (![school, otherSchool, child, otherChild].every(id => uuid.test(id))
    || school.toLowerCase() === otherSchool.toLowerCase()
    || child.toLowerCase() === otherChild.toLowerCase()) {
    throw new Error("Use distinct school IDs and distinct child IDs from the synthetic fixtures.");
  }

  const bearer = token => ({ Authorization: `Bearer ${token}` });
  const rpc = (token, payload) => ({
    method: "POST",
    headers: { ...bearer(token), apikey: key, "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });

  await check("web home", web, "/", 200, {}, async response => (await response.text()).includes("EdNexus"));
  await check("API liveness", api, "/health/live", 200);
  await check("anonymous membership denied", api, "/api/v1/me", 401);
  await check("admin membership via web", web, "/api/me", 200, { headers: bearer(adminToken) },
    async response => {
      const { memberships } = await response.json();
      return Array.isArray(memberships)
        && memberships.some(entry => entry.schoolId === school && entry.role === "school_admin")
        && !memberships.some(entry => entry.schoolId === otherSchool);
    });
  await check("admin roster", api, `/api/v1/schools/${school}/students?limit=1`, 200,
    { headers: bearer(adminToken) }, async response => (await response.json()).students?.length === 1);
  await check("other school roster denied", api, `/api/v1/schools/${otherSchool}/students`, 403,
    { headers: bearer(adminToken) });

  await check("guardian linked-child list", supabase, "/rest/v1/rpc/list_guardian_children", 200,
    rpc(guardianToken, { target_school_id: school }), async response => {
      const children = await response.json();
      return Array.isArray(children) && children.some(entry => entry.id === child)
        && !children.some(entry => entry.id === otherChild);
    });

  const summaryPath = "/rest/v1/rpc/get_guardian_child_summary";
  await check("guardian linked-child summary", supabase, summaryPath, 200,
    rpc(guardianToken, { target_school_id: school, target_student_id: child }), async response => {
      const summary = await response.json();
      return ["attendance", "invoices", "receipts"].every(field => Array.isArray(summary[field]));
    });
  await check("guardian unlinked child denied", supabase, summaryPath, 403,
    rpc(guardianToken, { target_school_id: school, target_student_id: otherChild }));
}

try {
  await run();
} catch (error) {
  console.error(`Staging smoke check failed: ${error.message}`);
  process.exitCode = 1;
}
