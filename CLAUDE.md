# Claude Code implementation guide

Implement DigitalDNS from the requirements in this file and `docs/`. Work in small, complete phases; keep the repository runnable after each phase. Before adding dependencies, check the current official documentation and choose maintained versions compatible with the project's runtime. Do not silently omit requirements or replace a requirement with a stub. If an external account/provider detail is unavailable, implement a documented adapter/configuration seam and a local development implementation.

## Product requirements

The service provides private recursive DNS for approved subscriber IP addresses. Users authenticate with Iranian mobile numbers. Existing users with a password can sign in with it or request SMS OTP; existing users without a password and new users use OTP. New users provide first and last name after OTP verification; a password is optional. SMS delivery must use a provider interface so providers such as Melipayamak can be added without changing auth business logic. Include rate limits, OTP expiry, one-time use, generic anti-enumeration responses where appropriate, secure password hashing, and session/token rotation/revocation.

Users can submit their observed public IP to register it for DNS. Treat browser-supplied IP as untrusted input: validate canonical IPv4/IPv6, enforce ownership/authentication, protect against spoofed proxy headers, and make updates idempotent. A user may have an admin-created subscription with expiry and traffic quota; quota `0` means unlimited. Expired subscriptions must be visibly expired in Django admin and excluded from DNS eligibility. Do not implement user self-service subscription purchasing in the initial scope.

The mobile-first web app has onboarding slides, authentication, dashboard, subscription state, service statistics, current observed IP, registered IP, and an IP registration action only when needed. Use accessible components, responsive layouts, theme support, typed API requests/responses, and generated frontend types from the backend OpenAPI schema. Avoid maintaining duplicate hand-written API types.

## Architecture and implementation constraints

- Monorepo with four top-level service folders: `backend/`, `frontend/`, `dns/`, `deploy/`.
- Separate containers/images for web API, frontend, workers, scheduler, PostgreSQL, Redis, and DNS resolver. Compose is the deployment bundle; do not combine unrelated runtimes into one image.
- One root `.env` is the source of deployment configuration. Keep `.env.example` complete, documented, safe to commit, and free of real credentials. Validate required settings at startup. Do not put secrets in image layers or source control.
- PostgreSQL is authoritative for accounts, subscriptions, IP registrations, and DNS desired state. Redis is for Django cache and Celery broker/results as appropriate, not the DNS answer cache.
- DNS ACL changes are asynchronous, durable, idempotent, observable and recoverable. Use a transactional outbox or equivalent reconciliation design so a committed subscription/IP change cannot be lost between database commit and queue publish. Add periodic reconciliation as a repair mechanism. Handle retries and duplicate events safely.
- Prefer PowerDNS Recursor for recursive service. Its native record and packet caches provide DNS caching; tune against measured workload and memory, not arbitrary inflated TTLs. Preserve DNS TTL semantics and DNSSEC validation. Keep per-node cache local and warm naturally. Redis is not in the DNS query path.
- Never expose an unrestricted resolver. Default-deny ACLs; allow only active, non-expired subscribers' registered IPs. Support IPv4 and IPv6 explicitly. Generate ACL state from authoritative backend state; write files atomically, validate, then reload ACLs using the supported Recursor control mechanism. A failed update must retain last known good ACL and alert. On startup, fail closed until a valid ACL is loaded.
- Protect the Recursor control socket/API, metrics, and health endpoints on private networks. Public DNS listener should expose only UDP/TCP 53 (and explicitly configured encrypted DNS endpoints if implemented). No public admin API. Do not trust PROXY protocol or forwarded headers unless the sender is allowlisted.
- Add bounded request/OTP/login abuse controls, input validation, audit events for admin subscription and ACL changes, structured logs with secret/OTP/token redaction, health/readiness checks, and useful metrics. Default to privacy-preserving DNS query logging (off or minimal aggregate telemetry); document retention if enabled.
- Deployment must account for host firewall rules, Docker UDP and TCP port publishing, graceful shutdown, persistent Postgres data, backups/restore, migrations, image pinning, restart policy and upgrade/rollback procedure. Never claim high availability from one host. Document multi-node resolver deployment and external load balancing as the production scaling path.
- Avoid hard-coding the install path; default installation path requested by the owner is `/opt/digitaldns` (Linux path; correct the originally mistyped `/otp`). Persistent data belongs under `/var/lib/digitaldns`.

## Required backend API surface

Define explicit request and response serializers and OpenAPI schemas for: auth method discovery, password login, OTP request/verification, profile completion, token refresh/revoke, authenticated dashboard, observed IP registration/status, public aggregate service stats, and current user subscription. Document authentication, errors, limits, and examples. Admin-only subscription CRUD is through Django admin initially. Stats must not expose personal data or exact sensitive operational details.

## Definition of done

1. Each service folder has a real buildable service, documented local workflow, health check, and production configuration; no placeholder implementation presented as complete.
2. Root Compose starts the complete local stack from the single `.env`, with persistent database data and no accidental public access to internal services.
3. Django admin can create subscriptions; active/expired state is clear; expired users lose DNS eligibility automatically without requiring a user request.
4. DNS accepts queries only from eligible registered addresses, handles IPv4/IPv6 and UDP/TCP, caches through Recursor's native caches, and ACL reconciliation survives restarts, retries, and worker failure.
5. OpenAPI is generated and frontend types are generated from it; request and response shapes are explicit.
6. Installer supports install, up, down, restart, status/logs, dependency checks (`docker`, Compose plugin, `jq`), OS/sudo detection, configurable Docker mirror placeholder, and installs itself as `/usr/local/bin/digitaldns`. Destructive data removal must be a separate explicit command with confirmation and backups.
7. Document secrets, SMS adapter configuration, DNS ports/ACL behavior, backups, upgrades, restore, firewall, and known single-node limitations.
8. Run and report relevant lint/type/build/integration checks. Do not claim verification that was not run.

## Suggested phases

1. Architecture and threat model; repository/service contracts.
2. Backend models, admin, auth, SMS adapter, API and OpenAPI.
3. Durable DNS entitlement/ACL reconciliation and Recursor configuration.
4. Frontend onboarding/auth/dashboard and generated API client.
5. Compose, installer, observability, backup/restore, and production runbook.
6. End-to-end verification, security review, and deployment rehearsal.

At phase boundaries update `docs/IMPLEMENTATION_STATUS.md` with completed work, commands actually run, failures, and remaining risks.
