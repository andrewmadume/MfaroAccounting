# Core delivery status

The signed-in Supabase project is `kuhjmenekmhteyvwwvoh` in Dumexie Technologies (eu-central-1). It was already created when setup resumed. The original public schema was inspected before the core migration. The core migration was applied successfully through the signed-in SQL Editor after explicit approval. A live verification query confirmed 12 accounting tables with row-level security enabled on every table. Public project configuration is saved locally in ignored .env.local.

Implemented locally: responsive Next.js workspace, local IndexedDB demo, contact CRUD and CSV exchange, draft invoices and quotations, quotation conversion, invoice posting, partial payments, cash expenses, manual journals, reversals for non-invoice journals, ledger, P&L, balance sheet, trial balance, receivables ageing, PDF invoices, manifest and offline fallback. Live Supabase Auth and RPC adapters are configured and verified through an authenticated owner workspace, company settings, existing ledger records and persistence after a full reload. See RELEASE.md for evidence and limits.

The initial application is deployed to Vercel and configured for live Supabase Auth; see RELEASE.md for verification evidence. Not production-ready: additional role/MFA/recovery end-to-end verification, full data-list pagination, owner activation of the implemented MFA policy, production rate-limit validation and security review remain. Advanced modules and integrations are planned, not implemented. No live banking, tax, payroll or payments integration exists.

## Local run

Use Node 22 or later. Run `npm ci`, `npm test`, `npm run build`, `npm start`. Open http://localhost:3000 and select Open demo company. `.env.example` lists public Supabase variables. Never configure a service-role key in the frontend.

## Database and API

Apply `supabase/migrations/20261231023126_core_accounting.sql` to an empty Supabase project after reviewing tests. Public entry points: `create_company(p_name,p_currency,p_country,p_year_start)`, `books_snapshot(cid)`, `app_command(cid,a)`. Authenticated users only. Commands contain UUID `key`, `type` and operation payload; a reused key with different data fails. Read tables use tenant membership RLS. Mutations serialize per company and are atomic. Deferred triggers enforce balanced journals; posted journal lines cannot change.

Roles: owner configures company and explicitly approves own work; accountant posts but cannot issue their own invoice drafts; clerk maintains contacts and drafts; auditor reads only. Membership provisioning is administrative in v0.1. Complete maker-checker queues for all sensitive transactions are a future requirement.

Money uses decimal.js in the demo and numeric in PostgreSQL. v0.1 supports two-decimal base currencies only. Financial reports derive from journals. Tax rates are manual inputs, not verified statutory configurations. No reopening of accounting periods is available. The Phase 1 extension adds full customer credit notes and recorded refunds; see PHASE1.md.

## User workflow

Create a customer. Create a draft invoice with lines and tax rates. Approve and post it; this debits receivables and credits revenue/tax. Record a payment to debit cash and credit receivables. Cash expenses debit the selected expense and credit cash. Use Reports to review statements; export source data as CSV. Download an invoice PDF from its row. Settings allows module visibility, company details and period locking. Live financial writes require internet; the service worker caches only the public offline page and icons.

## Roadmap

Complete Phase 1: secure live onboarding, MFA enforcement, broader approval queues and operational hardening. The Phase 1 extension implements procurement, reconciliation, full customer credits/refunds, additional reporting and integration/browser tests; see PHASE1.md. Phase 2: inventory/warehouses/POS/projects/CRM/appointments/employees/assets. Phase 3: payroll/manufacturing/budgets/consolidation/Mfaro integrations. Phase 4: subscriptions/portals/AI/industry extensions and operational hardening.

## Deployment runbook

Use the official andrewmadume/MfaroAccounting repository only. Connect it to Vercel with preview builds; main production releases must be gated by successful tests/build. Use separate Supabase projects for staging and production. Set the public URL and publishable key in Vercel. Configure Supabase Site URL and allowlisted auth redirects to match the deployment. Enable email confirmation, strong password rules, Auth rate limits and custom SMTP. Require verified MFA in database authorization before production financial records. Keep public schema grants minimal and inspect database advisors. Configure backups and test restoration, retention/export procedures and monitoring. Review POPIA applicability and country tax/payroll rules with qualified advisers. Do not enable production financial use before those controls are verified.




## Phase 1 extension

See [PHASE1.md](PHASE1.md) for invoice templates, purchases, bank reconciliation, full customer credits/refunds, reports, RPC contracts, limitations and the additive migration/deployment runbook. This extends functional coverage without declaring the system approved for production financial use. Session/MFA enforcement, owner-managed invitations, expense approvals and private attachments are implemented by the security extension. Owner MFA activation, recovery/role end-to-end verification, full financial-data pagination, backup/restore drills, monitoring and external security review remain.

See [security and administration](SECURITY.md) for the session/MFA policy, team invitations, expense approvals, private attachments, audit paging and remaining operational gates.
