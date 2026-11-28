"use client";

import { useEffect, useRef, useState, type FormEvent } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";

import { FeePayments } from "./fee-payments";
import { formatPaise, parsePaise } from "./fee-money";

type Invoice = {
  id: string;
  admission_number: string;
  student_name: string;
  description: string;
  due_on: string;
  amount_paise: string;
  outstanding_paise: string;
};

export function FeeInvoices({ client, schoolId, schoolName }: {
  client: SupabaseClient;
  schoolId: string;
  schoolName: string;
}) {
  const requestId = useRef<string | null>(null);
  const [invoices, setInvoices] = useState<Invoice[]>();
  const [selectedInvoice, setSelectedInvoice] = useState<Invoice>();
  const [offset, setOffset] = useState(0);
  const [reload, setReload] = useState(0);
  const [listError, setListError] = useState("");
  const [feedback, setFeedback] = useState("");
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    setInvoices(undefined);
    setListError("");

    async function load() {
      try {
        const { data, error } = await client.rpc("list_fee_invoices", {
          target_school_id: schoolId,
          page_offset: offset,
        }).abortSignal(controller.signal);
        if (error) throw error;
        if (!controller.signal.aborted) setInvoices(data ?? []);
      } catch {
        if (!controller.signal.aborted) setListError("Could not load invoices.");
      }
    }

    void load();
    return () => controller.abort();
  }, [client, schoolId, offset, reload]);

  async function createInvoice(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving) return;
    const form = event.currentTarget;
    const values = new FormData(form);
    const paise = parsePaise(String(values.get("amount")));
    if (paise === null) {
      setFeedback("Enter a positive rupee amount with up to two decimal places.");
      return;
    }

    requestId.current ??= crypto.randomUUID();
    setSaving(true);
    setFeedback("");
    try {
      const { error } = await client.rpc("create_fee_invoice", {
        target_school_id: schoolId,
        invoice_id: requestId.current,
        student_admission_number: String(values.get("admission")),
        invoice_description: String(values.get("description")),
        invoice_amount_paise: paise,
        invoice_due_on: String(values.get("due")),
      });
      if (error) {
        setFeedback(error.code === "PT404"
          ? "No student has that admission number in this school."
          : "Could not confirm invoice creation. Retry with the same details.");
        return;
      }
      requestId.current = null;
      form.reset();
      setFeedback("Invoice created.");
      setOffset(0);
      setReload(value => value + 1);
    } catch {
      setFeedback("Could not confirm invoice creation. Retry with the same details.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <section aria-label={`Fee invoices for ${schoolName}`}>
      <h3>Fee invoices for {schoolName}</h3>
      <form onSubmit={createInvoice} onChange={() => { requestId.current = null; setFeedback(""); }}>
        <fieldset disabled={saving}>
          <legend>Create invoice</legend>
          <p><label>Student admission number <input name="admission" required maxLength={64} /></label></p>
          <p><label>Description <input name="description" required maxLength={200} /></label></p>
          <p><label>Amount (INR) <input name="amount" inputMode="decimal" required maxLength={15} /></label></p>
          <p><label>Due date <input name="due" type="date" required /></label></p>
          <button>{saving ? "Creating…" : "Create invoice"}</button>
        </fieldset>
      </form>
      {feedback && <p role="status">{feedback}</p>}
      {listError ? <p role="alert">{listError}{" "}
        <button type="button" onClick={() => setReload(value => value + 1)}>Retry</button></p>
        : !invoices ? <p role="status">Loading invoices…</p>
        : invoices.length === 0 ? <p>No invoices on this page.</p>
        : <table>
          <caption>Invoices and outstanding balances</caption>
          <thead><tr><th>Student</th><th>Fee</th><th>Due</th><th>Amount</th><th>Outstanding</th><th>Payments</th></tr></thead>
          <tbody>{invoices.slice(0, 50).map(invoice => (
            <tr key={invoice.id}>
              <td>{invoice.student_name} · {invoice.admission_number}</td>
              <td>{invoice.description}</td><td>{invoice.due_on}</td>
              <td>{formatPaise(invoice.amount_paise)}</td>
              <td>{formatPaise(invoice.outstanding_paise)}</td>
              <td><button type="button" onClick={() => setSelectedInvoice(invoice)}
                aria-label={`View payments for ${invoice.student_name}, ${invoice.description}`}>View payments</button></td>
            </tr>
          ))}</tbody>
        </table>}
      <button type="button" disabled={!invoices || offset === 0} onClick={() => setOffset(value => value - 50)}>Previous</button>{" "}
      <button type="button" disabled={!invoices || invoices.length <= 50} onClick={() => setOffset(value => value + 50)}>Next</button>
      {selectedInvoice && (
        <>
          <p>{selectedInvoice.student_name} · {selectedInvoice.description}</p>
          <FeePayments key={selectedInvoice.id} client={client} schoolId={schoolId}
            invoiceId={selectedInvoice.id} onChanged={() => setReload(value => value + 1)} />
        </>
      )}
    </section>
  );
}
