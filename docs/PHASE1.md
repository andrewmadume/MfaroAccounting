# Phase 1 accounting extension

This release adds two invoice layouts based on the supplied references, procurement, manual bank reconciliation, full customer credits and recorded refunds, payables ageing, and cash-flow reporting. It extends the original core; it does not complete production security hardening or connect a bank/payment provider.

## Invoice templates

Open Settings → Invoice templates & branding. Choose Spacious green or Business blue, enter the company address, tax registration, contact information, payment details and default terms, and optionally upload a PNG/JPEG logo up to 256 KB. Download a fictional sample before saving. Select a different template and add billing/shipping, P.O., delivery and instructions when preparing an invoice. New invoices snapshot the issuer and customer details; later profile changes do not rewrite that snapshot. Older invoices fall back to current profile details. PDFs wrap descriptions, repeat table headers across pages, and include every item. Business blue includes a remittance slip. Standard PDF fonts support Latin characters; unsupported characters are replaced with question marks.

## Purchases

1. Add a supplier in Suppliers, including billing/delivery addresses and tax registration if needed.
2. In Purchases, create a purchase order using an expense or equipment account. Drafts do not post journals.
3. An owner or separate accountant approves the order. Owners may approve their own work.
4. Receive quantities against order lines, partially or in full. Over-receipts and repeated positions are rejected. These are operational receipts, not inventory valuation.
5. Create a supplier bill from a fully received order, or create a standalone bill. The supplier invoice reference must be unique for that supplier, ignoring case. A linked bill copies the exact order lines and supports one bill per order.
6. Approve & post the bill. Posting repeats the three-way match. The expense/equipment account is debited, accounts payable (2000) is credited. Select recoverable input tax only when appropriate; it debits account 1200. Otherwise tax forms part of purchase cost. No statutory tax configuration is supplied.
7. Record partial or full payments already made. This debits payable and credits primary bank/cash (1000); no money is transferred. Overpayments and payments preceding a bill are rejected.

Drafts can be deleted. Posted supplier documents cannot be deleted or reversed through the general journal screen. Supplier credit notes/returns, requisitions, RFQs, stock valuation and bill attachments remain future work.

## Bank reconciliation

Banking supports the primary bank/cash account 1000. There is no bank feed or transfer connection. Import a CSV with exactly these headers:

```csv
external_id,date,description,amount
bank-001,2026-12-01,Customer receipt,1150.00
bank-002,2026-12-02,Bank charge,-25.00
```

Use stable external IDs, ISO dates and signed decimal amounts without currency symbols or thousands separators. Positive means money in; negative means money out. Each import accepts 1–500 lines up to 2 MB. Its opening balance plus transactions must equal closing balance. Duplicate transaction IDs and overlapping statement periods are rejected atomically.

Review candidates and explicitly match each bank line to one equal signed cash-book entry. Matching does not create a journal. Record a missing charge as an expense first, then match it. Split/grouped matches and multiple bank accounts are not supported yet. Unmatch or delete an entirely unmatched import while it is open.

The reconciliation shows bank closing, outstanding book transactions, adjusted bank, ledger balance and difference. Finalization requires every bank line matched and a zero difference. The first opening must equal the cash-book balance before the start date; start earlier if uncleared older entries need matching. Later statements must be contiguous and open at the preceding finalized closing. Outstanding book entries carry forward. Finalization is permanent and blocks cash postings on or before the statement end date. Export the reconciliation as CSV for review.

## Full customer credits and refunds

Sales → Create full credit note credits the entire posted invoice once. Supply the reason/date and confirm review. It reverses invoice revenue and output tax, clears the invoice receivable and transfers prior receipts to customer credits payable (2200). Further receipts against that invoice are blocked. Record partial or full refunds already made from account 1000 up to the remaining customer credit balance. Refunds do not initiate payment. Credit notes remain in the audit trail and export as CSV. Line-level credits, credit-note PDFs, supplier credits and credit allocation to another invoice remain planned.

## Reporting

Reports contains P&L, balance sheet, trial balance, direct cash flow, receivables ageing and payables ageing. Ageing derives source-linked balances from posted journals through the report date and excludes future payments. Source/ledger comparison rows must be zero. Cash flow separates operating source-document movements, equipment investing and owner financing; other/mixed manual entries stay unclassified for accountant review. Cash-flow opening + movement must equal closing cash. CSV and print exports are available. This is not certified statutory reporting.

## Database and authorization

Apply migrations in filename order. The extension is `20261231072212_purchases_reconciliation_templates.sql`, following `20261231023126_core_accounting.sql`. It is additive: existing core rows and posted journals are retained. It adds new chart accounts, metadata columns, purchase/statement/credit tables, RLS SELECT policies, controlled authenticated RPC commands and finalized-period protection. Clients receive no direct table-write grants. Private legacy mutation helpers are not callable by clients. Snapshot helpers execute as invoker under tenant RLS.

All mutations serialize with the existing per-company advisory transaction lock, validate membership and roles server-side, and use UUID request keys. An identical key/payload/actor retries safely; reused keys with changed data fail. Posting preserves fixed precision and deferred balanced-journal checks. Financial numeric NaN/Infinity values are rejected. Accountants cannot approve their own purchase orders or supplier bills; owners may. Clerks prepare drafts and receipts; auditors read only. Imports, matching, finalization, payments, customer credits/refunds require an accountant or owner. Branding requires the owner.

### RPC commands

The public contract remains `app_command(cid: uuid, a: jsonb)`, followed by `books_snapshot(cid)` after success. Every command has `type` and a UUID `key`.

| type | Additional payload |
| --- | --- |
| documentSettings | settings: template, address, phone, email, website, taxNumber, paymentDetails, terms, logo |
| purchaseOrder | order: id, supplierId, date, expected, reference, account, items |
| approveOrder | id |
| receiveOrder | receipt: id, orderId, date, reference, items: [{position,quantity}] |
| billDraft | bill: id, supplierId, optional orderId, date, due, reference, account, recoverTax, items |
| postBill | id, date matching the bill |
| supplierPayment | id (bill), date, amount |
| deletePurchaseDraft | id, kind: order or bill |
| importStatement | statement: id,name,from,to,opening,closing; lines: [{id,externalId,date,description,amount}] |
| matchStatement | id (bank line), journalId, position |
| unmatchStatement | id (bank line) |
| finalizeStatement / deleteStatement | id (statement) |
| customerCredit | invoiceId, date, reason |
| customerRefund | id (credit note), date, amount |

Money is sent as decimal strings. Items contain description, quantity, price and tax percentage. Computed totals, statuses, numbering, creator and matching fields come from the server. For an order-linked bill the server obtains the supplier/account/items from the order. Receipt line positions and journal match positions are zero-based. New snapshots have schemaVersion 2 and arrays purchaseOrders, receipts, bills, supplierPayments, statements, statementLines and customerCredits.

## Validation and deployment

Run `npm ci --ignore-scripts`, `npm test`, `npm run typecheck`, `npm run build`, `npx playwright install --with-deps chromium`, `npm run test:e2e`. Windows uses installed Chrome; Linux CI uses Playwright Chromium. Browser tests use local demo records only. Database tests run both migrations in isolated PGlite databases with mocked auth, real SQL roles/RLS and RPC commands. No live financial fixtures are created.

The feature branch produces a Vercel preview. Apply the reviewed extension to the existing Supabase project before merging to main. Verify table RLS/grants, authenticated snapshots and unchanged original ledger aggregates using read-only queries. Wait for GitHub CI and the Vercel preview build to succeed, then merge. Main triggers the production build with `npm test && npm run build`. Verify the released commit and authenticated feature access after deployment.

The legacy snapshot/mutation functions remain private for compatibility within the migration. Rolling the frontend back to the preceding deployment is possible; do not destructively roll back financial schema after new documents have been posted. Make corrective forward migrations. Existing production hardening gaps in DELIVERY.md remain separate release requirements.

See [security and administration](SECURITY.md) for the session/MFA policy, team invitations, expense approvals, private attachments, audit paging and remaining operational gates.
