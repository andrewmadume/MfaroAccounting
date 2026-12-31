# Vercel release verification

Application: https://mfaroaccounting.vercel.app

- Target: production. Status: READY.
- Vercel project: mfaroaccounting (`prj_geSIJY3vS6iR2uevCkJFOWPuliMq`).
- Deployment: `dpl_CzEQVKGSN9LBvuAp81QesqjEUcPk`.
- Deployed source commit: `9c7c1053627e7be57edcbf51d7a19778c29a31be`, official repository, `feat/core-accounting`.
- Framework: Next.js 16.5.3; Node.js 22. Build duration approximately 36 seconds.
- Build gate: `npm test && npm run build`. Both accounting tests and the production build passed on Vercel. GitHub CI also passed for the deployed commit.

The first deployment used the Vercel source-file API with the committed source. Vercel rejected Git repository linking because its GitHub integration does not have repository access. Automatic deployments from GitHub are therefore not configured. Authorize the official repository in the Vercel GitHub integration, connect this existing Vercel project, then enable production from main and previews from feature branches after checks. Do not create another repository or Vercel project.

## Live checks completed

The public production address loads the sign-in page with Supabase enabled. A deliberately invalid sign-in receives `Invalid login credentials` from live authentication. No real user's credentials were used. Email/password signup is enabled; email confirmation is enabled; anonymous sign-in is disabled.

Supabase Site URL is https://mfaroaccounting.vercel.app. Exact redirect allowlist entries are that origin and https://mfaroaccounting-andrew-madumes-projects.vercel.app. No wildcard redirect was added. No administrative key is used by the frontend.

The deployed demo workspace opens successfully. A local-only invoice draft calculated quantity 3 × price 0.10 plus manually entered 15% tax as subtotal 0.30, tax 0.05, total 0.35 and saved successfully. The mobile dashboard was checked at a 390px viewport; document width fit the viewport with no horizontal overflow. The browser reported no console errors in the observed page session. Raster application icons are included.

Vercel runtime logs contained no error/fatal entries in the 30-minute post-deployment scan. This application uses static hosting with Supabase client requests, so absence of Vercel function logs does not establish the absence of client or database failures. No log drains or external monitoring are configured.

## Authenticated verification completed

After the account owner completed sign-in and company setup, the live authenticated workspace was verified. Company profile, country, base currency, financial-year start, enabled modules and owner membership were visible in Settings. A full reload revalidated the session and loaded the same company and existing records from Supabase. Existing invoice and partial-payment journals balanced; receivables ageing matched the invoice outstanding balance; trial balance and balance-sheet reconciliation each showed zero difference. No browser console errors were observed. Verification was read-only: no company settings, financial records or period locks were changed. Business identifiers and financial values are excluded from this public release record. This verifies one owner session; further role, MFA and recovery-flow checks remain part of production hardening.

The app is an initial core release, not approved for real financial records. Outstanding controls and modules are documented in DELIVERY.md. PR #1 remains a draft pending the remaining release review and production controls. No source branch was merged automatically.

