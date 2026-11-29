"use client";

import { useState } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";

type CheckoutOptions = {
  key: string;
  order_id: string;
  amount: number;
  currency: "INR";
  name: string;
  handler: () => void;
  modal: { ondismiss: () => void };
};

type CheckoutWindow = Window & {
  Razorpay?: new (options: CheckoutOptions) => { open: () => void };
};

export function SandboxCheckoutButton({ client, schoolId, invoiceId, ready }: {
  client: SupabaseClient;
  schoolId: string;
  invoiceId: string;
  ready: boolean;
}) {
  const [busy, setBusy] = useState(false);
  const [completed, setCompleted] = useState(false);
  const [message, setMessage] = useState("");

  async function openCheckout() {
    const Razorpay = (window as CheckoutWindow).Razorpay;
    if (!Razorpay || busy || completed) return;

    setBusy(true);
    setMessage("");
    try {
      const { data, error } = await client.auth.getSession();
      if (error || !data.session) {
        setMessage("Sign in again to start test checkout.");
        setBusy(false);
        return;
      }

      const storageKey = `ednexus:sandbox-checkout:${data.session.user.id}:${schoolId}:${invoiceId}`;
      const requestId = sessionStorage.getItem(storageKey) ?? crypto.randomUUID();
      sessionStorage.setItem(storageKey, requestId);
      const query = new URLSearchParams({ schoolId, invoiceId, requestId });
      const response = await fetch(`/api/sandbox-checkout?${query}`, {
        method: "POST",
        headers: { Authorization: `Bearer ${data.session.access_token}` },
        cache: "no-store",
      });
      const result = await response.json();
      if (!response.ok) {
        setMessage(result.error ?? "Could not open test checkout.");
        setBusy(false);
        return;
      }

      if (typeof result.keyId !== "string" || !result.keyId.startsWith("rzp_test_")
        || typeof result.orderId !== "string" || !result.orderId.startsWith("order_")
        || !Number.isSafeInteger(result.amount) || result.amount <= 0 || result.currency !== "INR") {
        throw new Error("Invalid sandbox order");
      }

      new Razorpay({
        key: result.keyId, order_id: result.orderId, amount: result.amount,
        currency: "INR", name: "EdNexus Test Checkout",
        handler: () => {
          setCompleted(true);
          setBusy(false);
          setMessage("Test checkout returned successfully. Webhook verification is separate. No fee receipt was created.");
        },
        modal: { ondismiss: () => {
          setBusy(false);
        } },
      }).open();
    } catch {
      setMessage("Could not confirm test checkout. Retry from this tab.");
      setBusy(false);
    }
  }

  return (
    <>
      {" "}<button type="button" disabled={!ready || busy || completed} onClick={() => void openCheckout()}>
        {busy ? "Opening test checkout…" : "Pay online (test)"}
      </button>
      {message && <span role="status"> {message}</span>}
    </>
  );
}
