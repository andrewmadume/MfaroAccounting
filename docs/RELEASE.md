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

## Verification still requiring the account owner

Complete signup/email confirmation and sign in to the application (the application account is separate from the Supabase dashboard login). Positive live session establishment, authenticated company onboarding and persistence must be observed before claiming successful end-to-end sign-in verification. No email address, password, account, or fake session was manufactured for that check.

The app is an initial core release, not approved for real financial records. Outstanding controls and modules are documented in DELIVERY.md. PR #1 remains a draft pending positive live sign-in verification and remaining release review. No source branch was merged automatically.
