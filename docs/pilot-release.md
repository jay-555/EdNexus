# EdNexus pilot release

Use a dedicated staging Supabase project and synthetic records for all release rehearsals. Record the release commit and environment against each result.

## Verification before rollout

| Check | Expected result |
| --- | --- |
| Apply all migrations to an empty staging database | Each migration applies in order and the expected RPCs are available |
| Start the deployed web and ASP.NET services | Web sign-in loads, API liveness returns success, and the authenticated membership request identifies the correct school |
| Test two schools and each pilot role | Admins and accountants see only their school, teachers see assigned sections, guardians see linked children, and principals see only their school totals |
| Import a sample roster twice | Preview writes nothing, invalid files apply no rows, valid retries create no duplicates |
| Mark attendance and correct a mark | The required reason is recorded, other slots stay intact, and a stale revision is rejected |
| Record and reverse a sample payment | One receipt per request, outstanding balance matches the register before and after reversal, and the original receipt remains visible |
| Publish a notice and revoke a guardian link | The other school cannot read the notice, and refreshing after revocation removes access to the former linked child |
| Rehearse recovery | Restore a staging backup to a separate database, then rerun sign-in and reconcile known attendance, invoice, and receipt totals |

For each row, record the operator, UTC timestamp, commit, expected and observed results, and any issue link. Capture evidence with synthetic identifiers. Do not record access tokens or connection strings.

## Release and pilot exit

1. Confirm a pilot school sponsor, provision authorized accounts, and agree on the roster format and the opening fee balance with the school.
2. Review staging results with the school administrator, teacher, and accountant. Preserve a known-good application build and rehearse recovery before importing live data.
3. Apply reviewed migrations and deploy the API and web for the approved release commit. Run the sign-in and role-based smoke checks again against the intended pilot environment.
4. Monitor marked section-days, reconciled sample receipts, and guardian adoption against the agreed baselines. Review issues with the pilot school over the first four weeks.

If rollout fails, stop imports and payment entry, preserve evidence, and return to the known-good application build if schema compatibility permits. Use the verified database recovery procedure if required. Reconcile all payment activity since the recovery point before resuming collections.

The embedded PostgreSQL run checks migrations and database rules with a stub Auth schema. Staging, restore, and school acceptance require their own evidence.

## Automated staging smoke check

Prepare two synthetic schools. In the first school, provision a school admin and a separate guardian, and enroll two synthetic students. Link the guardian to one student only. The admin should have no membership in the second school. Start the web and API services against the same staging Supabase project.

Set the following environment variables in a private shell or CI secret store and run `npm run test:staging --prefix supabase`:

| Variables | Value |
| --- | --- |
| `EDNEXUS_STAGING_WEB_URL`, `EDNEXUS_STAGING_API_URL`, `EDNEXUS_STAGING_SUPABASE_URL` | Staging service origins |
| `EDNEXUS_STAGING_SUPABASE_PUBLISHABLE_KEY` | Staging publishable key |
| `EDNEXUS_STAGING_ADMIN_TOKEN`, `EDNEXUS_STAGING_GUARDIAN_TOKEN` | Current access tokens from the two synthetic accounts |
| `EDNEXUS_STAGING_SCHOOL_ID`, `EDNEXUS_STAGING_OTHER_SCHOOL_ID` | First and second synthetic school UUIDs |
| `EDNEXUS_STAGING_LINKED_CHILD_ID`, `EDNEXUS_STAGING_UNLINKED_CHILD_ID` | The two student UUIDs in the first school |

The check uses read-only requests to verify app reachability, authenticated access, and denied requests across the school and guardian boundaries. Record its pass/fail output with the staging release evidence. Run the remaining manual checks in the table above, including backup recovery.

## Free personal staging demo

1. Create a **Supabase Free** project in Mumbai. Apply the repository migrations in order and use only the synthetic fixtures described above.
2. In Render, create a Blueprint from this GitHub repository and select the **Free** API service in Singapore. Supply the Supabase project URL and publishable key when prompted. Open the assigned Render URL with `/health/live` and wait for HTTP 200 before testing sign-in. The service may need to wake after inactivity.
3. In Vercel, import this repository as a Next.js project with root directory `apps/web` on **Hobby**, for a personal, non-commercial demo. Set `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` to the staging project values. Set server-only `EDNEXUS_API_URL` to the Render service origin. Deploy and open the assigned URL on a phone.
4. Run the automated staging smoke check above. Use the host-provided URLs and avoid adding paid resources or enabling trials.
