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
