"use client";

import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { useEffect, useRef, useState, type FormEvent } from "react";

import { AttendanceSettings } from "./attendance-settings";
import { FeeInvoices } from "./fee-invoices";
import { GuardianPortal } from "./guardian-portal";
import { GuardianLinks } from "./guardian-links";
import { SchoolNotices } from "./school-notices";
import { PrincipalDashboard } from "./principal-dashboard";
import { RosterImport } from "./roster-import";

import { TeacherAttendance } from "./teacher-attendance";

type Membership = { schoolId: string; schoolName: string; role: string };

function parseMemberships(value: unknown): Membership[] {
  if (!Array.isArray(value)) throw new Error("Invalid memberships");
  return value.map((entry: Partial<Membership> & { school_id?: string; school_name?: string }) => {
    const schoolId = entry?.schoolId ?? entry?.school_id;
    const schoolName = entry?.schoolName ?? entry?.school_name;
    const role = entry?.role;
    if (typeof schoolId !== "string" || !schoolId || typeof schoolName !== "string" || typeof role !== "string") {
      throw new Error("Invalid school membership");
    }
    return { schoolId, schoolName, role };
  });
}

const projectUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;
const publishableKey = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
let authClient: SupabaseClient | undefined;

export function SchoolAccess() {
  const currentToken = useRef<string | null>(null);
  const [token, setToken] = useState<string | null>();
  const [memberships, setMemberships] = useState<Membership[] | null>(null);
  const [requestVersion, setRequestVersion] = useState(0);
  const [membershipError, setMembershipError] = useState("");
  const [authError, setAuthError] = useState("");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (!projectUrl || !publishableKey) return;

    try {
      const client = (authClient ??= createClient(projectUrl, publishableKey));
      const { data: { subscription } } = client.auth.onAuthStateChange((_, session) => {
        const nextToken = session?.access_token ?? null;
        if (currentToken.current !== nextToken) {
          currentToken.current = nextToken;
          setMemberships(null);
          setMembershipError("");
        }
        setToken(nextToken);
      });
      return () => subscription.unsubscribe();
    } catch {
      setAuthError("Sign-in configuration is invalid.");
      setToken(null);
    }
  }, []);

  useEffect(() => {
    if (!token) return;

    const controller = new AbortController();
    setMemberships(null);
    setMembershipError("");

    async function loadMemberships() {
      try {
        const response = await fetch("/api/me", {
          headers: { Authorization: `Bearer ${token}` },
          signal: controller.signal,
          cache: "no-store",
        });

        if (!response.ok) {
          if (!controller.signal.aborted && currentToken.current === token) {
            setMembershipError(response.status === 401
              ? "Your session could not be verified. Sign out and sign in again."
              : "School access is unavailable. Try again.");
          }
          return;
        }

        const profile: { memberships: unknown } = await response.json();
        const memberships = parseMemberships(profile.memberships);
        if (!controller.signal.aborted && currentToken.current === token) setMemberships(memberships);
      } catch {
        if (!controller.signal.aborted && currentToken.current === token) setMembershipError("School access is unavailable. Try again.");
      }
    }

    void loadMemberships();
    return () => controller.abort();
  }, [token, requestVersion]);

  async function signIn(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!authClient) return;

    const form = new FormData(event.currentTarget);
    setBusy(true);
    setAuthError("");
    try {
      const { error } = await authClient.auth.signInWithPassword({
        email: String(form.get("email")).trim(),
        password: String(form.get("password")),
      });
      if (error) setAuthError("Sign-in failed. Check your email and password and try again.");
    } catch {
      setAuthError("Sign-in is unavailable. Try again.");
    } finally {
      setBusy(false);
    }
  }

  async function signOut() {
    if (!authClient) return;

    setBusy(true);
    setAuthError("");
    try {
      const { error } = await authClient.auth.signOut({ scope: "local" });
      if (error) setAuthError("Sign-out failed. Try again.");
    } catch {
      setAuthError("Sign-out failed. Try again.");
    } finally {
      setBusy(false);
    }
  }

  if (!projectUrl || !publishableKey) return <p>School sign-in is awaiting configuration.</p>;
  if (token === undefined) return <p role="status">Checking your session…</p>;

  return (
    <section>
      {authError && <p role="alert">{authError}</p>}
      {token ? (
        <>
          <h2>Your school access</h2>
          {membershipError ? (
            <>
              <p role="alert">{membershipError}</p>
              <button type="button" onClick={() => setRequestVersion(version => version + 1)}>Retry</button>
            </>
          ) : memberships === null ? (
            <p role="status">Loading memberships…</p>
          ) : memberships.length === 0 ? (
            <p>Your account has no school membership. Contact your school administrator.</p>
          ) : (
            <ul>
              {memberships.map(({ schoolId, schoolName, role }) => (
                <li key={`${schoolId}:${role}`}>{schoolName} · {role.replaceAll("_", " ")}</li>
              ))}
            </ul>
          )}
          {memberships?.filter(({ role }) => role === "school_admin").map(({ schoolId, schoolName }) => (
            <div key={schoolId}>
              <RosterImport schoolId={schoolId} schoolName={schoolName} token={token} />
              <GuardianLinks schoolId={schoolId} schoolName={schoolName} token={token} />
              {authClient && <AttendanceSettings client={authClient} schoolId={schoolId} schoolName={schoolName} />}
            </div>
          ))}
          {memberships?.filter(({ role }) => role === "teacher").map(({ schoolId, schoolName }) => (
            authClient && <TeacherAttendance key={schoolId} client={authClient} schoolId={schoolId} schoolName={schoolName} />
          ))}
          {Array.from(new Map(memberships?.filter(({ role }) => role === "school_admin" || role === "accountant")
            .map(membership => [membership.schoolId, membership])).values()).map(({ schoolId, schoolName }) => (
            authClient && <FeeInvoices key={schoolId} client={authClient} schoolId={schoolId} schoolName={schoolName} />
          ))}
          {Array.from(new Map(memberships?.map(membership => [membership.schoolId, membership])).values())
            .map(({ schoolId, schoolName }) => (
              authClient && <SchoolNotices key={schoolId} client={authClient} schoolId={schoolId} schoolName={schoolName}
                canPublish={memberships?.some(membership => membership.schoolId === schoolId && membership.role === "school_admin") ?? false} />
            ))}
          {memberships?.filter(({ role }) => role === "guardian").map(({ schoolId, schoolName }) => (
            authClient && <GuardianPortal key={schoolId} client={authClient} schoolId={schoolId} schoolName={schoolName} />
          ))}
          {Array.from(new Map(memberships?.filter(({ role }) => role === "principal" || role === "school_admin")
            .map(membership => [membership.schoolId, membership])).values()).map(({ schoolId, schoolName }) => (
            authClient && <PrincipalDashboard key={schoolId} client={authClient} schoolId={schoolId} schoolName={schoolName} />
          ))}
          <button type="button" onClick={signOut} disabled={busy}>Sign out</button>
        </>
      ) : (
        <form onSubmit={signIn}>
          <h2>School sign-in</h2>
          <p><label>Email <input name="email" type="email" autoComplete="username" required /></label></p>
          <p><label>Password <input name="password" type="password" autoComplete="current-password" required /></label></p>
          <button disabled={busy || !authClient}>{busy ? "Signing in…" : "Sign in"}</button>
        </form>
      )}
    </section>
  );
}
