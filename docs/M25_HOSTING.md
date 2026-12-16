# M25.2 — Hosting and cost decision

Proposed architecture: Cloudflare static web hosting (Workers Static Assets
or Pages Direct Upload after provider selection), four distinct deployments:
customer production, private operator console, access-restricted staging,
and the backend-free public demo. Use provider HTTPS URLs initially; buy a
custom domain only after name/ownership approval. Do not connect automatic
production deploys to main. Require explicit release approval in M25.3.
No provider project, DNS record or domain has been created.

The existing Supabase organization is Free and has two active projects
(internal ERP and company website). Neither is an appropriate new
commercial SaaS target. Supabase Free permits two active free projects.
A proposed separate Pro organization with two Micro projects (production
and staging) would be $25 base plus $10 additional compute per month,
approximately AED 129 before tax, overage and other costs; verify actual
quote with the selected organization before provisioning. One paid
production project plus local-only staging would be approximately AED 92
but does not satisfy hosted staging acceptance. Existing projects stay
untouched. Do not assume entitlement to additional free projects by
creating another organization. No purchase authorized.
Cloudflare static requests can be free under plan limits; private access,
dynamic workloads, monitoring, storage, scanning, email, domain, backup
and billing services have separate plan/usage considerations.

References (checked December 16, 2026):
https://supabase.com/pricing
https://supabase.com/docs/guides/platform/billing-faq
https://developers.cloudflare.com/pages/functions/pricing/
https://developers.cloudflare.com/pages/get-started/direct-upload/
https://developers.cloudflare.com/pages/configuration/headers/
https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments

scripts/m25_prepare_web_release.py prepares a clean prebuilt static
directory, writes security headers and SHA-256 file manifest, rejects
obvious unexpected secret/source map/SQL/worker files and requires an
explicit target and exact commit. Unit tests are wired into existing CI.
This helper alone does NOT prove the compiled build targets the approved
backend, prevent every secret leak, validate CSP or deploy anything.
M25.3 must bind build flags to approved target, verify artifacts against
the manifest, validate actual browser behavior, test headers and
authentication/authorization, configure immutable releases, cache
invalidation and approval controls. No deployment token needed yet.
Robots noindex is not access control; staging and operator hosting
require actual access controls. Keep live integration flags false.
Email and ChatGPT notifications only, no WhatsApp.
