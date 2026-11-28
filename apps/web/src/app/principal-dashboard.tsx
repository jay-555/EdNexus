"use client";

import { useEffect, useState, type FormEvent } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";
import { formatPaise } from "./fee-money";

type Summary = {
  attendance: { present: number; absent: number; late: number };
  fees: { invoiced_paise: string; collected_paise: string; outstanding_paise: string };
};

function todayInIndia() {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Kolkata" }).format(new Date());
}

export function PrincipalDashboard({ client, schoolId, schoolName }: {
  client: SupabaseClient;
  schoolId: string;
  schoolName: string;
}) {
  const [query, setQuery] = useState(() => ({ date: todayInIndia() }));
  const [summary, setSummary] = useState<Summary>();
  const [error, setError] = useState(false);

  useEffect(() => {
    const controller = new AbortController();

    async function load() {
      try {
        const { data, error } = await client.rpc("get_principal_dashboard", {
          target_school_id: schoolId, target_date: query.date,
        }).abortSignal(controller.signal);
        if (error || !data) throw error ?? new Error("Missing summary");
        if (!controller.signal.aborted) setSummary(data);
      } catch {
        if (!controller.signal.aborted) setError(true);
      }
    }

    void load();
    return () => controller.abort();
  }, [client, schoolId, query]);

  function refresh(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const date = String(new FormData(event.currentTarget).get("date"));
    setSummary(undefined);
    setError(false);
    setQuery({ date });
  }

  return (
    <section aria-label={`Principal dashboard for ${schoolName}`}>
      <h3>Principal dashboard for {schoolName}</h3>
      <form onSubmit={refresh}>
        <label>Attendance date{" "}
          <input name="date" type="date" defaultValue={query.date} max={todayInIndia()} required />
        </label>{" "}
        <button>Load summary</button>
      </form>
      {error ? <p role="alert">Could not load school totals. Try again.</p>
        : !summary ? <p role="status">Loading school totals…</p>
        : <>
          <h4>Attendance marks for {query.date}</h4>
          <p>Each recorded session or period counts as one mark.</p>
          <dl>
            <dt>Present</dt><dd>{summary.attendance.present}</dd>
            <dt>Absent</dt><dd>{summary.attendance.absent}</dd>
            <dt>Late</dt><dd>{summary.attendance.late}</dd>
          </dl>
          <h4>Fee totals across all invoices</h4>
          <dl>
            <dt>Invoiced</dt><dd>{formatPaise(summary.fees.invoiced_paise)}</dd>
            <dt>Collected after reversals</dt><dd>{formatPaise(summary.fees.collected_paise)}</dd>
            <dt>Outstanding</dt><dd>{formatPaise(summary.fees.outstanding_paise)}</dd>
          </dl>
        </>}
    </section>
  );
}
