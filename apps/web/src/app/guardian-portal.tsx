"use client";

import Script from "next/script";
import { useEffect, useState } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";
import { formatPaise } from "./fee-money";
import { SandboxCheckoutButton } from "./sandbox-checkout-button";

const sandboxEnabled = process.env.NEXT_PUBLIC_ENABLE_SANDBOX_CHECKOUT === "true";

type Child = { id: string; display_name: string; admission_number: string };
type Summary = {
  attendance: { attendance_date: string; attendance_slot: number; status: string; attendance_mode: string; enrollment_id: string }[];
  invoices: { id: string; description: string; due_on: string; amount_paise: string; outstanding_paise: string }[];
  receipts: { receipt_number: string; description: string; amount_paise: string; method: string; recorded_at: string; reversed_at: string | null }[];
};

export function GuardianPortal({ client, schoolId, schoolName }: {
  client: SupabaseClient;
  schoolId: string;
  schoolName: string;
}) {
  const [children, setChildren] = useState<Child[]>();
  const [selectedId, setSelectedId] = useState("");
  const [reload, setReload] = useState(0);
  const [error, setError] = useState(false);

  useEffect(() => {
    const controller = new AbortController();

    async function load() {
      setError(false);
      setChildren(undefined);
      try {
        const { data, error } = await client.rpc("list_guardian_children", {
          target_school_id: schoolId,
        }).abortSignal(controller.signal);
        if (error) throw error;
        if (controller.signal.aborted) return;
        const linkedChildren: Child[] = data ?? [];
        setChildren(linkedChildren);
        setSelectedId(current => linkedChildren.some(child => child.id === current)
          ? current : linkedChildren[0]?.id ?? "");
      } catch {
        if (!controller.signal.aborted) setError(true);
      }
    }

    void load();
    return () => controller.abort();
  }, [client, schoolId, reload]);

  return (
    <section aria-label={`Guardian portal for ${schoolName}`}>
      <h3>Your children at {schoolName}</h3>
      <button type="button" onClick={() => {
        setChildren(undefined);
        setReload(value => value + 1);
      }}>Refresh child access</button>
      {error ? <p role="alert">Could not load linked children.</p>
        : !children ? <p role="status">Loading linked children…</p>
        : children.length === 0 ? <p>No children are linked. Contact your school administrator.</p>
        : <>
          <label>Child{" "}
            <select value={selectedId} onChange={event => setSelectedId(event.target.value)}>
              {children.map(child => (
                <option key={child.id} value={child.id}>{child.display_name} · {child.admission_number}</option>
              ))}
            </select>
          </label>
          {selectedId && <ChildSummary key={selectedId} client={client} schoolId={schoolId} childId={selectedId} />}
        </>}
    </section>
  );
}

function ChildSummary({ client, schoolId, childId }: { client: SupabaseClient; schoolId: string; childId: string }) {
  const [checkoutReady, setCheckoutReady] = useState(false);
  const [checkoutLoadError, setCheckoutLoadError] = useState(false);
  const [summary, setSummary] = useState<Summary>();
  const [error, setError] = useState("");

  useEffect(() => {
    const controller = new AbortController();
    async function load() {
      try {
        const { data, error } = await client.rpc("get_guardian_child_summary", {
          target_school_id: schoolId, target_student_id: childId,
        }).abortSignal(controller.signal);
        if (controller.signal.aborted) return;
        if (error?.code === "42501") {
          setError("Access to this child has changed. Refresh child access.");
          return;
        }
        if (error || !data) throw error ?? new Error("Missing summary");
        setSummary(data);
      } catch {
        if (!controller.signal.aborted) setError("Could not load the summary. Refresh child access to retry.");
      }
    }
    void load();
    return () => controller.abort();
  }, [client, schoolId, childId]);

  if (error) return <p role="alert">{error}</p>;
  if (!summary) return <p role="status">Loading child summary…</p>;

  return (
    <>
      <h4>Recent attendance</h4>
      {summary.attendance.length === 0 ? <p>No attendance marks.</p> : <ul>{summary.attendance.map(mark => (
        <li key={`${mark.enrollment_id}:${mark.attendance_date}:${mark.attendance_slot}`}>
          {mark.attendance_date} · {mark.attendance_mode === "once_daily" ? "Daily"
            : mark.attendance_mode === "twice_daily" ? `Session ${mark.attendance_slot}` : `Period ${mark.attendance_slot}`}
          {" · "}{mark.status}
        </li>
      ))}</ul>}
      <h4>Recent fee invoices</h4>
      {sandboxEnabled && (
        <Script id="razorpay-test-checkout" src="https://checkout.razorpay.com/v1/checkout.js"
          onReady={() => setCheckoutReady(true)} onError={() => setCheckoutLoadError(true)} />
      )}
      {checkoutLoadError && <p role="alert">Test checkout could not load. Refresh to retry.</p>}
      {summary.invoices.length === 0 ? <p>No fee invoices.</p> : <ul>{summary.invoices.map(invoice => (
        <li key={invoice.id}>{invoice.description} · Due {invoice.due_on} · {formatPaise(invoice.amount_paise)}
          {" · Outstanding "}{formatPaise(invoice.outstanding_paise)}
          {sandboxEnabled && BigInt(invoice.outstanding_paise) > BigInt(0) && (
            <SandboxCheckoutButton client={client} schoolId={schoolId} invoiceId={invoice.id} ready={checkoutReady} />
          )}
        </li>
      ))}</ul>}
      <h4>Recent receipts</h4>
      {summary.receipts.length === 0 ? <p>No receipts.</p> : <ul>{summary.receipts.map(receipt => (
        <li key={receipt.receipt_number}>
          Receipt {receipt.receipt_number} · {receipt.description} · {formatPaise(receipt.amount_paise)} · {receipt.method}
          {" · "}{new Date(receipt.recorded_at).toLocaleDateString("en-IN", { timeZone: "Asia/Kolkata" })}
          {receipt.reversed_at && " · Reversed"}
        </li>
      ))}</ul>}
    </>
  );
}
