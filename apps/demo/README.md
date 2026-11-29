# EdNexus Phase 1 demo

Run with Node.js 24.

```bash
npm ci
npm run dev
```

Open http://localhost:3000. Use the sidebar to switch roles and **Reset demo** to restore the starting records. The demo uses a single fictional school and guardian account. JSON seeds the browser data and edits persist in local storage.

Try this walkthrough:

1. In School admin, preview and import the sample roster, link DEMO-003 to the demo guardian, and publish a notice.
2. In Teacher, select the class and date, mark DEMO-003 Present, then change the mark to Late with a correction reason.
3. In Accountant, invoice DEMO-003 for ₹500 and record a ₹200 payment.
4. In Guardian, pick DEMO-003 and check the corrected attendance, notice, ₹300 balance and ₹200 receipt. DEMO-002 is unlinked and absent from the child selector.
5. In Principal, check the attendance and fee totals. Switch back to Accountant and reverse the payment with a reason, then check that the guardian balance returns to ₹500 and the receipt is marked Reversed.

The CSV preview uses a simplified two-column format. Role switching demonstrates workflows with browser-only data. To integrate real services, implement the async `DemoRepository` interface in `src/demo/data.ts` and map the actions and returned view data to the application API.
