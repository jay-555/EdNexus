# Razorpay Test Mode webhook

Apply the sandbox payments and webhook intake migrations to staging. The backend route is POST /api/v1/webhooks/razorpay/test. It remains unavailable until both backend-only variables are set:

- RazorpaySandbox__WebhookSecret: the webhook secret you configure in Razorpay Test Mode.
- RazorpaySandbox__SupabaseSecretKey: the staging Supabase sb_secret_ API key. Keep it on the Render backend.

Register the HTTPS route in Razorpay Test Mode and subscribe to order.paid. The endpoint verifies the signature against the raw body, matches the provider order and amount, and records the event once. Unknown orders receive a retryable response. Checkout order creation is still required before testing a real sandbox delivery. This endpoint does not record invoice payments or issue receipts.

[Razorpay webhook signature and duplicate delivery documentation](https://razorpay.com/docs/webhooks/validate-test)
