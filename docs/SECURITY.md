# Security and Phase 1 administration

This release adds database-enforced session checks, company MFA policy, owner-managed membership and invitations, pending expense approvals, private source-document attachments, a paginated audit viewer, application command throttling, idle-session handling, HSTS and a project-specific CSP connection allowlist.

## Activate the existing company’s MFA requirement

Existing companies retain access during rollout. In Settings → Security, team & audit, select Set up / verify authenticator. The account owner must personally scan the QR code and enter the code. Never send QR codes or authenticator secrets in chat. After verification, select Require MFA for this company. This activation requires a verified MFA session in the database and cannot be undone through the app. Every member must then enroll and verify MFA before reading or writing company data. New companies require verified MFA before creation and start with MFA required.

An account with any verified factor must present a valid AAL2 session even before its company enables mandatory MFA. Direct table reads and RPC writes use the same rule. Database access also checks confirmed email, an existing unexpired auth.sessions row and current tenant membership; revoked sessions and removed memberships are rejected on subsequent requests even with unexpired JWTs. Authorization never trusts user-editable metadata. The browser clears live records on sign-out or failed revalidation, revalidates on focus and every minute, and signs out an idle live workspace after 15 minutes. Idle tracking uses input events and is not a substitute for provider-level refresh-token/session lifetime settings.

## Team invitations

Owners with verified MFA can load the team, change roles, remove access, create or revoke invitations. The last owner cannot be removed or demoted. Invitations permit accountant, clerk or auditor roles; promoting an owner is a separate explicit membership action. A maximum of 25 active invitations per company is permitted. Codes are random 256-bit values; only SHA-256 hashes are stored. Codes expire after 48 hours and are bound to the recipient’s confirmed email. Acceptance requires MFA and is single-use. Reissuing an invitation for an email invalidates the preceding code. No email is sent automatically: share codes privately with the named recipient. New users can accept a code from the company-setup screen after MFA; existing users can accept in Settings. Never put invitation codes in URLs or logs.

## Expense approvals

Add expense now creates a pending request without a journal. Owners or a different accountant approve and post it from Expenses → Expense approval queue. The owner may approve their own work. Rejection records a terminal rejected status without posting. Approval uses the original request details, respects accounting/reconciled bank locks, posts once and records the reviewer. Direct legacy expense-posting RPC actions are blocked. Existing posted expenses are retained. This is a cash-expense queue, not employee reimbursements or OCR.

## Private attachments

Documents links files to existing invoices, bills or expenses/requests. The company-documents bucket is private, capped at 5 MB per file and accepts PDF, PNG and JPEG MIME types. The UI additionally checks signatures before upload. Paths encode company/type/record/random UUID. Storage RLS validates both current membership/MFA and that the source record belongs to that company. Auditors can read; other members can append. No client overwrite or delete policy is granted. Downloads use the authenticated SDK, not public or signed URLs. Files are untrusted: malware scanning, legal retention rules and administrator deletion are not implemented. Up to 100 recent attachments per record are listed.

## Audit and throttling

Settings loads audit records in descending ID order, 50 per request, scoped by tenant membership and MFA. Team operations and MFA activation are recorded. Approval posting also retains the existing expense audit entry and request reviewer. Company accounting commands are serialized and limited to 300 new successful commands per minute; idempotent retries do not consume additional slots. This is an application limit, not an edge/network DDoS control. Auth endpoint rate limits belong to Supabase Auth.

## Migration and release

Apply 20261231090823_security_team_approvals.sql after the two preceding migrations. It tightens existing membership checks, adds controlled team APIs and expense request records, creates the private attachment bucket/policies, retains the older private helpers with client execution revoked, and extends snapshots with securityVersion 1, company.requireMfa and expenseRequests. No existing posted journal is changed.

New RPCs: session_access() returns only the caller’s company IDs/names/roles and access state; team_admin(cid,a) accepts list/invite/revokeInvite/role/remove and requires an owner with MFA; accept_invite(secret) requires the recipient’s confirmed email and MFA; audit_page(cid,before_id) returns up to 50 audit rows. New accounting actions are requireMfa, expenseRequest, approveExpense and rejectExpense. The existing public command and snapshot contracts remain in place.

Run the complete unit/SQL, TypeScript, build and browser suites before merging. Tests mock Auth and Storage schemas, exercise actual PostgreSQL RLS roles and tenant access, revoked sessions, MFA downgrade, last-owner protection, email-bound/single-use invitations, separate expense approval, private file read/insert/overwrite/delete authorization, and security headers. Browser financial mutations run only in the local demo. Live verification must remain read-only; do not create financial fixtures in the user’s company.

## Operational completion gates

- Owner: enroll an authenticator and activate the company’s mandatory-MFA policy; verify another authorized recovery owner before relying on that account alone. Identity-verified recovery is an administrator procedure, never an in-app MFA bypass.
- Configure a verified SMTP sending domain/provider and verify confirmation/recovery delivery. Provider credentials must be entered through the service’s secure configuration UI, not committed or pasted into chat.
- Verify Supabase Auth rate limits, session time-box/inactivity settings and password protection options supported by the current plan. Do not enable paid add-ons without a budget.
- Configure approved backup retention and perform a restore drill into a separate isolated project. Include Storage objects in the recovery plan; a database-only dump does not contain file bytes. No production restore or destructive rollback is authorized by this runbook.
- Set up error/availability monitoring with redaction and retention controls. The current static application’s Vercel function logs do not cover all client/Auth/database failures.
- Use separate staging/production databases, complete role/MFA/recovery end-to-end checks with designated test accounts, and obtain an independent security review before declaring production readiness.
- Full data-list pagination, strict nonce-based script CSP, malware scanning, supplier/line-level credit workflows and extended approval queues remain work items. The current static Next.js shell still needs inline framework scripts; this release tightens connect-src without claiming strict-script CSP.

These are outstanding completion gates, not features represented as configured or tested. The deployed application remains a controlled core release until the gates are met.
