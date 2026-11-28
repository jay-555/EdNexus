"use client";

import { useEffect, useRef, useState, type FormEvent } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";
import { formatPaise, parsePaise } from "./fee-money";

type Receipt = {
  receipt_number: string;
  amount_paise: string;
  method: string;
  recorded_at: string;
  reversed_at: string | null;
  reversal_reason: string | null;
};

export function FeePayments({ client, schoolId, invoiceId, onChanged }: {
  client: SupabaseClient;
  schoolId: string;
  invoiceId: string;
  onChanged: () => void;
}) {
  const requestId = useRef<string | null>(null);
  const [receipts, setReceipts] = useState<Receipt[]>();
  const [reload, setReload] = useState(0);
  const [listError, setListError] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");

  useEffect(() => {
    const controller = new AbortController();
    setReceipts(undefined);
    setListError(false);

    async function load() {
      try {
        const { data, error } = await client.rpc("list_fee_receipts", {
          target_school_id: schoolId, target_invoice_id: invoiceId,
        }).abortSignal(controller.signal);
        if (error) throw error;
        if (!controller.signal.aborted) setReceipts(data ?? []);
      } catch {
        if (!controller.signal.aborted) setListError(true);
      }
    }

    void load();
    return () => controller.abort();
  }, [client, schoolId, invoiceId, reload]);

  function refresh() {
    setReload(value => value + 1);
    onChanged();
  }

  async function record(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    const form = event.currentTarget;
    const fields = new FormData(form);
    const paise = parsePaise(String(fields.get("amount")));
    if (paise === null) {
      setMessage("Enter a positive rupee amount with up to two decimal places.");
      return;
    }

    requestId.current ??= crypto.randomUUID();
    setBusy(true);
    setMessage("");
    try {
      const { error } = await client.rpc("record_offline_fee_payment", {
        target_school_id: schoolId, target_invoice_id: invoiceId,
        payment_request_id: requestId.current, payment_amount_paise: paise,
        payment_method: String(fields.get("method")),
      });
      if (error?.code === "PT409") {
        setMessage("Payment conflicts with the current balance or an earlier submission. Review the ledger.");
        refresh();
        return;
      }
      if (error) throw error;
      requestId.current = null;
      form.reset();
      setMessage("Payment recorded. The receipt appears below.");
      refresh();
    } catch {
      setMessage("Could not confirm the payment. Retry with the same details to avoid a duplicate.");
    } finally {
      setBusy(false);
    }
  }

  async function reverse(event: FormEvent<HTMLFormElement>, receipt: Receipt) {
    event.preventDefault();
    if (busy || receipt.reversed_at) return;
    const reason = String(new FormData(event.currentTarget).get("reason")).trim();
    if (!reason) {
      setMessage("Enter a reversal reason.");
      return;
    }
    if (!window.confirm(`Reverse receipt ${receipt.receipt_number} and restore its amount to the outstanding balance?`)) return;

    setBusy(true);
    setMessage("");
    try {
      const { error } = await client.rpc("reverse_offline_fee_payment", {
        target_school_id: schoolId, target_receipt_number: receipt.receipt_number, reversal_reason: reason,
      });
      if (error) throw error;
      setMessage("Payment reversed.");
      refresh();
    } catch {
      setMessage("Could not confirm the reversal. Refresh receipts before continuing.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section aria-label="Invoice payments">
      <h4>Payments and receipts</h4>
      <form onSubmit={record} onChange={() => { requestId.current = null; setMessage(""); }}>
        <fieldset disabled={busy}>
          <legend>Record an offline payment</legend>
          <label>Amount (INR) <input name="amount" inputMode="decimal" required maxLength={15} /></label>{" "}
          <label>Method <select name="method">
            <option value="cash">Cash</option><option value="bank">Bank transfer</option><option value="upi">UPI</option>
          </select></label>{" "}
          <button>Record payment</button>
        </fieldset>
      </form>
      {message && <p role="status">{message}</p>}
      <button type="button" disabled={busy} onClick={refresh}>Refresh receipts and balance</button>
      {listError ? <p role="alert">Could not load receipts.</p>
        : !receipts ? <p role="status">Loading receipts…</p>
        : receipts.length === 0 ? <p>No receipts for this invoice.</p>
        : <ul>{receipts.map(receipt => (
          <li key={receipt.receipt_number}>
            <p>Receipt {receipt.receipt_number} · {formatPaise(receipt.amount_paise)} · {receipt.method} ·{" "}
              {new Date(receipt.recorded_at).toLocaleString("en-IN", { timeZone: "Asia/Kolkata" })}</p>
            {receipt.reversed_at ? <p>Reversed · {receipt.reversal_reason}</p> : (
              <form onSubmit={event => void reverse(event, receipt)}>
                <label>Reversal reason <input name="reason" required maxLength={500} disabled={busy} /></label>{" "}
                <button disabled={busy}>Reverse payment</button>
              </form>
            )}
          </li>
        ))}</ul>}
    </section>
  );
}
