# MfaroAccounting

**Big Ideas. Smarter Accounting.**

Mfaro Software accounting PWA. This repository is the authoritative source.

## Delivery plan

1. Core accounting: tenant isolation, authentication, onboarding, contacts, invoices, partial payments, expenses, double-entry ledger, statements and installable application shell.
2. Operations: inventory, warehouses, POS, jobs, CRM, appointments, employees and assets.
3. Advanced accounting: payroll, manufacturing, budgets, consolidation and authorised integrations.
4. Commercial release: subscriptions, portals, AI review workflows, industry extensions and production hardening.

Implementation is incremental. No banking, payment, payroll or tax integration is represented as live until configured and verified. See docs for architecture, database design, deployment and user guidance as implementation lands.

## Architecture

Next.js App Router and TypeScript on Vercel; Supabase Auth and PostgreSQL with row-level security. Financial mutations run in atomic database functions with fixed precision decimals, explicit authorisation, period locks and unique idempotency keys. Posted journals are immutable; corrections use reversals. The PWA caches only its public shell; financial writes require an authenticated online connection.

## Design system

Royal blue `#0066FF`, deep navy `#001B64`, emerald `#00B894`, gold `#FFC928`, workspace grey `#F4F6FA`, white and alert red `#DC3545`. Responsive grouped navigation, accessible forms, keyboard focus, compact financial tables and light/dark themes.

## Release status

Initial development. Not yet approved for production financial records. Country tax and payroll configurations require independent jurisdiction-specific validation.

## Live application

The initial core release is available at https://mfaroaccounting.vercel.app. See [release verification](docs/RELEASE.md) for deployment and authenticated-access evidence, and [delivery guide](docs/DELIVERY.md) for setup and limitations.

## Run locally

Use Node.js 22 or later. Run npm ci, npm test, npm run build, then npm start. Copy .env.example to .env.local and configure only your Supabase project URL and publishable key. Open http://localhost:3000. Demo mode is available without cloud credentials.



## Phase 1 accounting workflows

Invoice templates, procurement, supplier bills/payments, reviewed CSV bank reconciliation, full customer credits/refunds, payables ageing and cash flow are described in [the Phase 1 guide](docs/PHASE1.md). Apply the extension migration after the core schema before using these live features.

See [security and administration](docs/SECURITY.md) for the session/MFA policy, team invitations, expense approvals, private attachments, audit paging and remaining operational gates.
