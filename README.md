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

### Browser sign-in

Copy `apps/web/.env.example` to `apps/web/.env.local` and enter the same Supabase project URL and publishable key used by the API. Keep `EDNEXUS_API_URL` server-only and use the ASP.NET API origin. Start both applications. For the pilot, provision a confirmed email/password account in Supabase Auth and give that account a school membership. Sign in at the web root, verify the school and role displayed, reload to check session restoration, then sign out. Repeat with a second account in a different school and an account with no memberships.

## Student roster foundation (EN-04)

Apply `supabase/migrations/20261128130000_student_roster.sql` after the school membership migration. After applying all roster migrations, test on a development database using `psql -v ON_ERROR_STOP=1 -f supabase/tests/student_roster.sql`. The test uses synthetic records and rolls them back.

The private schema contains academic years, sections, students, enrollments and guardian links. School admins and principals can read their own school's roster as database-authenticated users. Guardians can read their linked students and enrollments. Teacher roster access requires a section assignment model and is not granted yet. Keep this schema outside the exposed Data API schemas. CSV import and guardian link management screens are follow-up work.

### Staff roster API

Apply `supabase/migrations/20261128140000_list_roster_students.sql` after the roster foundation migration. With a school admin or principal access token, call `GET /api/v1/schools/{schoolId}/students?limit=50`. Pass `nextAfter` as the URL-encoded `after` parameter to continue. If the final page is exactly full, the next request returns an empty page. Requests for another school's roster receive 403.

### CSV roster import

After applying the roster import migration, an authenticated school admin can POST a UTF-8 CSV as the request body to `/api/v1/schools/{schoolId}/student-imports/preview` or `/api/v1/schools/{schoolId}/student-imports/commit`. Use the header `admission_number,display_name,grade,section` and send at most 500 student records per request. Issue row numbers count CSV records, with the header as row 1. Preview reports issues without writing. Commit revalidates the file and applies it atomically if there are no issues. Reimporting updates the student's name and preserves the current enrollment. A section change must use a separate transfer workflow. The school must already have an active academic year and matching sections.

School admins can also upload a CSV from the signed-in web home page. Choose a file for the intended school, select **Preview**, and correct any reported rows before selecting **Import students**. The browser upload limit is 256 KB.

### Guardian link API

Apply the guardian-link management migration. A school admin can list a student's guardian links with `GET /api/v1/schools/{schoolId}/students/{studentId}/guardians`. Append `/{guardianId}` and use PUT to link an existing guardian member or DELETE to unlink. Both mutations are safe to retry. Verify the guardian's relationship with the school before linking. Unlinking removes the guardian's access to that student's roster information. In the browser, school admins can load a student by their roster ID, link an existing guardian by their account UUID, and unlink a guardian. Provision guardian accounts separately.

## Daily attendance foundation (EN-05)

Apply the daily attendance migration after the roster and guardian migrations. It adds teacher section assignments, daily attendance records, and correction history. An assigned teacher can write through the `save_daily_attendance` RPC. Use revision 0 for initial marking and the current revision for a correction. Corrections require a reason and record the previous and new statuses with the teacher ID. The RPC reports HTTP 409 for stale revisions. Run `supabase/tests/daily_attendance.sql` against a migrated development database. Apply the teacher attendance register migration to enable the signed-in teacher screen. Provision section assignments as a database administrator. Teachers select a date and slot, load assigned students, and save individual marks or corrections.

### Section attendance modes

The attendance-mode migration keeps existing marks in the **Once Daily** mode (slot 0). A school admin can call `set_section_attendance_mode` before marks are recorded for that section. **Twice Daily** uses slots 1 and 2. **Per Class** uses numbered periods (1–99), pending a timetable integration to verify which periods are scheduled. Teachers mark or correct a particular slot using `save_attendance_slot`. After applying the section settings list migration, school admins can choose the mode for each existing section from **Attendance settings** on the signed-in home page. A section with recorded marks displays its saved mode as locked.

## Fee ledger foundation (EN-06)

Apply the fee ledger migration. Each invoice is denominated in INR paise and can receive multiple partial payments. Each offline payment applies to one invoice and receives a stable receipt number. Receipt numbers come from a database-wide sequence and can have gaps. Using the same request ID on the same invoice returns the original receipt when the payment details match. A full reversal restores the balance and retains the original payment and receipt. The reversal records the operator and reason.

The payment and reversal RPCs require a school admin or accountant. Apply the fee invoice workflow migration to enable invoice creation by student admission number and a paginated outstanding-balance view in the school admin and accountant portal. Apply the fee receipts migration to enable **View payments** for each invoice. School admins and accountants can record offline payments, view receipts, and reverse a payment with a reason. A reversal corrects the ledger and does not send money. Use synthetic invoices until the workflow is verified in development.

## School notices (EN-07)

Apply the school notices migration. In the signed-in portal, school admins can publish a plain-text notice for their school. Current members, including guardians, can read that school's published notices. The feed loads 20 at a time. The pilot uses immediate in-app publication.

## Guardian portal (EN-07)

Apply the guardian portal migration. A signed-in guardian can select a linked child and view up to 30 recent attendance marks, 20 recent fee invoices with outstanding balances, and 30 recent receipts, including reversal status. The summary checks the guardian link on every request. Choose **Refresh child access** after a relationship changes.

## Principal dashboard (EN-07)

Apply the principal dashboard migration. Principals and school admins can view present, absent, and late mark counts for a selected date, plus cumulative fee totals for their school. Attendance counts are per recorded slot. Fee totals include all invoices and exclude reversed payments from collections.

## Pilot release (EN-08)

Run `npm ci --prefix supabase` and `npm test --prefix supabase` to apply all migrations and execute the SQL verification suites in a fresh embedded PostgreSQL database. Review [the pilot release runbook](docs/pilot-release.md) for live staging and recovery checks.
