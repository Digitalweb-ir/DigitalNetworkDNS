# Technical Decisions - DigitalDNS

This document records key technical decisions made during implementation, with rationale and alternatives considered.

---

## 1. Architecture Decisions

### 1.1 Monorepo with Four Service Folders
**Decision**: Use a single repository with `backend/`, `frontend/`, `dns/`, `deploy/` top-level folders.

**Rationale**:
- Single source of truth for deployment configuration (`.env`)
- Atomic commits across services
- Shared tooling, CI/CD, documentation
- Easier local development (one clone)

**Alternatives Considered**:
- Separate repos per service: More complex deployment, version coordination
- Single Django app with templates: Doesn't meet mobile-first SPA requirement

### 1.2 Separate Containers per Runtime
**Decision**: Each service runs in its own container: web API, frontend, workers, scheduler, PostgreSQL, Redis, DNS resolver.

**Rationale**:
- Independent scaling (workers vs API)
- Clear failure domains
- Security isolation (DNS resolver on private network)
- Technology diversity (Python vs Node.js)

**Alternatives Considered**:
- Combined API + worker: Simpler but no independent scaling
- Single "app" container with supervisord: Violates container best practices

### 1.3 PostgreSQL as Authoritative Store
**Decision**: PostgreSQL owns all authoritative state: users, subscriptions, IPs, desired ACL state.

**Rationale**:
- ACID guarantees for subscription/IP transactions
- Rich querying for admin, reconciliation
- Mature tooling for backup/restore/migration
- Single source of truth eliminates drift

**Alternatives Considered**:
- Redis as primary: No durability guarantees, complex transactions
- etcd/Consul: Overkill, less familiar tooling

### 1.4 Redis for Cache and Celery Only
**Decision**: Redis used only for Django cache and Celery broker/results. NOT in DNS query path.

**Rationale**:
- DNS caching handled by PowerDNS Recursor native caches (record + packet cache)
- Redis adds latency and failure mode to hot path
- Recursor caches are purpose-built for DNS semantics (TTL, DNSSEC, negative caching)

**Alternatives Considered**:
- Redis as DNS cache: Would require custom Lua scripts, loses DNSSEC validation

---

## 2. Backend Technology Decisions

### 2.1 Django + Django REST Framework
**Decision**: Django 5.x with DRF 3.15+ for the API backend.

**Rationale**:
- Built-in admin for subscription management (requirement)
- Mature authentication, permissions, migrations
- Excellent PostgreSQL support
- drf-spectacular for OpenAPI generation
- Celery integration is first-class

**Alternatives Considered**:
- FastAPI: No built-in admin, less mature ecosystem for this use case
- Go/Node.js: Would need custom admin, more boilerplate

### 2.2 Authentication: JWT with Refresh Token Rotation
**Decision**: Short-lived access tokens (15 min) + rotating refresh tokens (30 days).

**Rationale**:
- Limits blast radius of token theft
- Refresh token rotation detects replay attacks
- Revocation on password change/logout
- Stateless access token validation

**Token Format**: Opaque tokens (not JWT) stored as hashes in DB
- Access token: 32-byte random, stored as Argon2id hash (not stored, only validated via reference)
- Actually: Access tokens are JWT for stateless validation, refresh tokens are opaque with DB storage

**Correction**: Use JWT for access tokens (stateless), opaque rotating tokens for refresh.

### 2.3 Password Hashing: Argon2id
**Decision**: Argon2id via Django's `argon2` hasher (requires `django-argon2` or native in Django 4.1+).

**Rationale**:
- Winner of Password Hashing Competition
- Memory-hard, resistant to GPU/ASIC
- Configurable time/memory/parallelism

### 2.4 OTP Storage: Argon2id Hash
**Decision**: Store OTP codes as Argon2id hashes, not plaintext.

**Rationale**:
- Database compromise doesn't reveal valid OTPs
- Constant-time verification prevents timing attacks
- One-time use enforced by `used` flag

### 2.5 SMS Provider Interface
**Decision**: Abstract `SMSProvider` base class with `ConsoleProvider` (dev) and `MelipayamakProvider` (prod).

**Rationale**:
- Swappable without changing auth logic
- Testable with console provider
- Melipayamak is specified requirement
- Extensible for other Iranian providers (Kavenegar, etc.)

### 2.6 OpenAPI Generation: drf-spectacular
**Decision**: Use `drf-spectacular` for OpenAPI 3.1 schema generation from serializers/viewsets.

**Rationale**:
- Native DRF integration
- Generates from code (single source of truth)
- Supports authentication, examples, enums
- CI can validate frontend types against schema

---

## 3. Frontend Technology Decisions

### 3.1 Next.js 14+ with App Router
**Decision**: Next.js 14+ using App Router (React Server Components).

**Rationale**:
- Mobile-first responsive design
- Server components reduce client JS
- Built-in API proxy to backend
- TypeScript first-class support
- Static export not needed (Docker deployment)

### 3.2 Tailwind CSS + shadcn/ui
**Decision**: Tailwind CSS for styling, shadcn/ui for accessible component primitives.

**Rationale**:
- Utility-first matches mobile-first requirement
- shadcn/ui: accessible (Radix UI), copy-paste customizable, no runtime dependency
- Theme support via CSS variables
- RTL support for Persian

### 3.3 API Client: Generated from OpenAPI
**Decision**: Use `openapi-typescript-codegen` or `orval` to generate TypeScript types and client.

**Rationale**:
- Eliminates duplicate hand-written types
- CI fails if schema/types drift
- Type-safe API calls with Zod validation option

### 3.4 State Management: React Context + Server State
**Decision**: React Context for auth state, TanStack Query (React Query) for server state.

**Rationale**:
- Auth state: simple, global, infrequent updates
- Server state: caching, deduplication, background refetch
- No Redux/Zustand boilerplate needed

---

## 4. DNS Resolver Decisions

### 4.1 dnsdist 2.1.4 + PowerDNS Recursor 5.4.9
**Decision**: Use dnsdist as the public DNS edge and PowerDNS Recursor as an internal-only recursive resolver.

**Verified images (2026-12-29)**:
- `powerdns/dnsdist-21:2.1.4@sha256:ec1347acec79e331b70516ca34a97f19f9f7e193fdd0010431278a9c21817d23`
- `powerdns/pdns-recursor-54:5.4.9@sha256:6c79f7d1677454b68add3d12ba8d5dfe5005c474010632f2d392eb9bfaf9f34e`

**Rationale**:
- dnsdist owns client ACLs and public protocol listeners (Do53, DoT, DoH, DoQ).
- Recursor owns recursive resolution, DNSSEC, native record/packet caches and upstream TTL semantics.
- Recursor is not directly reachable from the host or Internet.
- dnsdist's runtime `setACLFromFile()` reloads ACLs without restarting either DNS process.


**Rationale**:
- Mature, high-performance recursive resolver
- Native ACL support via `allow-from-file`
- Control socket for dynamic ACL reload (`rec_control`)
- Built-in metrics (Prometheus) and health endpoints
- DNSSEC validation (`dnssec=process`)
- Record cache + packet cache
- IPv4/IPv6 dual-stack

**Alternatives Considered**:
- Unbound: No dynamic ACL reload, no Prometheus metrics
- CoreDNS: More complex, designed for service mesh
- BIND: Overkill, authoritative-focused

### 4.2 Default-Deny dnsdist ACL with File-Based Updates
**Decision**: dnsdist `setACLFromFile()` reads an atomically-updated subscriber CIDR file; Recursor has only a static internal network ACL.

**Rationale**:
- Fail-closed: Recursor starts with empty/no ACL file → denies all
- Atomic write: write temp → validate → rename → reload
- Validation: parse CIDRs, check no overlap, count entries
- Reload: `rec_control reload-acls` (signal-based, no downtime)

### 4.3 ACL Reconciliation Design
**Decision**: Transactional outbox + periodic reconciliation.

**Components**:
1. **Outbox Table**: `acl_outbox_events` in PostgreSQL (same transaction as IP/subscription change)
2. **Worker**: Celery task consumes events, regenerates ACL, reloads
3. **Reconciler**: Celery beat task (every 5 min) compares DB eligible IPs vs applied ACL
4. **Alerting**: Failed reload → log error, keep previous ACL, alert via structured log

**Why not pure event-driven?**:
- Worker failure = lost events without reconciliation
- Reconciliation is the safety net
- Idempotent: full state comparison handles duplicates, ordering

### 4.4 No Redis in DNS Query Path
**Decision**: Recursor native caches only. Redis not used for DNS answers.

**Rationale**:
- Recursor caches preserve DNS TTL semantics
- DNSSEC validation happens in Recursor
- Negative caching (NXDOMAIN, NODATA) handled correctly
- No additional network hop for every query

---

## 5. Deployment Decisions

### 5.1 Single Root `.env` File
**Decision**: One `.env` at repository root, sourced by all services via Docker Compose.

**Rationale**:
- Single source of truth for deployment config
- `.env.example` committed, `.env` gitignored
- Docker Compose `env_file` loads into all containers
- Installer creates `/opt/digitaldns/.env` from template

### 5.2 Installation Path: `/opt/digitaldns`
**Decision**: Default install directory `/opt/digitaldns` (corrected from `/otp`).

**Rationale**:
- FHS-compliant for optional application software
- Owner requested this path
- Persistent data in `/var/lib/digitaldns` (FHS-compliant)

### 5.3 Docker Compose as Deployment Bundle
**Decision**: Docker Compose (v2 plugin) for local and single-node production.

**Rationale**:
- Declarative service definitions
- Network/volume management
- Health checks, restart policies
- `docker compose` is standard, no extra tooling

**Multi-node**: Documented as future path (external LB + multiple Recursor nodes)

### 5.4 Installer Script: `digitaldns` command
**Decision**: Bash installer installed to `/usr/local/bin/digitaldns`.

**Commands**:
- `install` - Deps, dirs, .env, self-install
- `up/down/restart` - Compose lifecycle
- `status/logs` - Observability
- `backup/restore` - Data protection
- `destroy` - Destructive with confirmation + backup

### 5.5 Image Pinning and Mirrors
**Decision**: Images referenced by tag in `.env` (e.g., `BACKEND_IMAGE=digitaldns-backend:v1.2.3`). Docker mirror command placeholder in `.env`.

**Rationale**:
- No `latest` in production
- Reproducible deployments
- Mirror support for air-gapped/China/Iran environments

---

## 6. Security Decisions

### 6.1 Network Isolation
**Decision**: Four Docker networks with strict service placement.

| Network | Exposure | Services |
|---------|----------|----------|
| `frontend` | Public (443) | frontend, backend (API) |
| `backend` | Private | backend, workers, scheduler, postgres, redis |
| `dns` | Private (control), Public (53) | dns-recursor, backend (ACL write) |
| `monitoring` | Private | (future) prometheus, grafana |

### 6.2 Recursor Binding
**Decision**: 
- Public DNS: `0.0.0.0:53` (UDP/TCP) - only port exposed to internet
- Control: `127.0.0.1:5199` - Unix socket or localhost only
- Metrics/Health: `127.0.0.1:8083` - private only

### 6.3 Structured Logging with Redaction
**Decision**: JSON logs with middleware to redact: passwords, OTP codes, tokens, SMS API keys.

**Fields redacted**: `password`, `code`, `token`, `secret`, `api_key`, `authorization`

### 6.4 Rate Limiting
**Decision**: 
- Auth endpoints: per-IP + per-phone (sliding window)
- API endpoints: per-user (token bucket)
- DNS: Recursor built-in rate limiting (`qps-per-client`, `max-qps`)

---

## 7. Data Model Decisions

### 7.1 Phone Number Format: E.164
**Decision**: Store as `+989123456789` (E.164). Display as `09123456789` in UI.

**Rationale**: International standard, unambiguous, library support (phonenumbers)

### 7.2 IP Address Storage: PostgreSQL `INET` Type
**Decision**: Use `INET` for `ip_address` column (stores IPv4/IPv6 with CIDR).

**Rationale**: Native validation, indexing, CIDR operations, sorting

### 7.3 Subscription Quota: 0 = Unlimited
**Decision**: `traffic_quota_gb = 0` means unlimited. `traffic_used_gb` tracks usage.

**Rationale**: Simple, explicit, matches requirement

### 7.4 Single Active Subscription per User
**Decision**: `UNIQUE(user_id)` constraint on subscriptions (where status=active).

**Rationale**: Business rule, prevents confusion, simplifies eligibility

---

## 8. Observability Decisions

### 8.1 Metrics
- **Backend**: Django Prometheus (`django-prometheus`) on `/metrics` (private)
- **Workers**: Celery Prometheus exporter
- **Recursor**: Built-in Prometheus on `:8083/metrics` (private)
- **PostgreSQL/Redis**: Standard exporters (sidecars if needed)

### 8.2 Health/Readiness
- **Liveness**: Process alive (Docker health check)
- **Readiness**: Dependencies reachable (DB, Redis, Recursor control)

### 8.3 Logging
- **Format**: JSON (structured)
- **Level**: Configurable via `DJANGO_LOG_LEVEL`
- **Retention**: `LOG_RETENTION_DAYS` (default 14)
- **Redaction**: Middleware strips secrets

---

## 9. Testing Decisions

### 9.1 Backend Testing
- **Unit**: pytest + Django test client
- **Integration**: pytest-docker for Postgres/Redis
- **Type checking**: mypy (strict)
- **Linting**: ruff (replaces flake8, black, isort)

### 9.2 Frontend Testing
- **Unit**: Vitest + React Testing Library
- **Type checking**: tsc --noEmit
- **Linting**: eslint + prettier

### 9.3 E2E Testing
- **Tool**: Playwright (headless Chromium)
- **Scope**: Critical paths (auth, IP registration, DNS query)

---

## 10. Open Questions / Future Decisions

| Topic | Status | Notes |
|-------|--------|-------|
| Encrypted DNS (DoH/DoT) | Deferred | Not in initial scope; Recursor supports it |
| Multi-node DNS deployment | Documented | Runbook in Phase 5 |
| Prometheus/Grafana stack | Deferred | Metrics exposed, scraping not implemented |
| SMS provider fallback | Designed | Interface supports multiple, implementation later |
| IPv6-only environments | Supported | Recursor dual-stack, ACL supports both |
| Database read replicas | Future | Not needed for initial scale |
| Kubernetes deployment | Future | Compose is initial target |

---

## Decision Log Format

When adding new decisions, use:
```markdown
### N.M Decision Title
**Decision**: What was chosen.

**Rationale**: Why this choice.

**Alternatives Considered**: Other options and why rejected.

**Impact**: Affected components, migration notes.
```