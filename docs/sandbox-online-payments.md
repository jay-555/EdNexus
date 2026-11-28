# EN-09 Sandbox online payments

Use Razorpay Test Mode with synthetic invoices. This change adds private storage for checkout requests and provider event IDs. It does not expose a payment route or create receipts.

## Next integration slice

1. Authenticate the caller and resolve the invoice and balance on the server. Use the existing invoice school boundary. A repeated checkout request must reuse its EdNexus order rather than automatically creating another provider order.
2. Use server-side test credentials to create the provider order in INR paise. Preserve the provider order ID and handle an ambiguous provider timeout through reconciliation before retrying.
3. Verify the webhook signature over the original body using the webhook secret before reading the payload. Validate the provider order, amount and currency. Deduplicate events by the provider event ID and handle out-of-order deliveries. Preserve the ability to reprocess an event if receipt posting fails.
4. Exercise duplicate, late and invalid deliveries in the sandbox. Keep sandbox events and receipts isolated from the school fee ledger. Add live ledger posting only after settling the idempotency and reconciliation design.

[Razorpay webhook validation](https://razorpay.com/docs/webhooks/validate-test)
