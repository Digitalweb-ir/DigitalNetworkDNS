# Threat Model - DigitalDNS

## System Overview

DigitalDNS provides private recursive DNS resolution for authenticated subscribers. The system consists of:
- **Frontend**: Next.js web application (public HTTPS)
- **Backend API**: Django REST API (public HTTPS)
- **Workers**: Celery workers for async tasks (private network)
- **Scheduler**: Celery beat for periodic tasks (private network)
- **PostgreSQL**: Authoritative data store (private network)
- **Redis**: Cache and Celery broker (private network)
- **dnsdist**: Public DNS edge (UDP/TCP 53, DoT/DoQ 853, optional SNI-routed DoH)
- **PowerDNS Recursor**: Internal-only recursive DNS resolver (no published host ports)

## Trust Boundaries

```
┌─────────────────────────────────────────────────────────────────────┐
│                         PUBLIC INTERNET                              │
├─────────────────────┬───────────────────────────────────────────────┤
│  HTTPS (443)        │  DNS UDP/TCP (53)                             │
│  ┌─────────────┐    │  ┌─────────────────────────────────────────┐  │
│  │  Frontend   │    │  │     PowerDNS Recursor                    │  │
│  │  (Next.js)  │    │  │  - Public listener: 0.0.0.0:53          │  │
│  └──────┬──────┘    │  │  - Default-deny ACL                     │  │
└─────────┼───────────┘  └──────────────────┬──────────────────────┘  │
          │                                    │                        │
          │ HTTPS                              │ Private Network        │
          ▼                                    ▼                        │
┌─────────────────────────────────────────────────────────────────────┐
│                      PRIVATE NETWORK (Docker Compose)               │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌───────────┐  │
│  │   Backend   │  │   Workers   │  │  Scheduler  │  │  Recursor │  │
│  │   (Django)  │  │  (Celery)   │  │  (Celery)   │  │  Control  │  │
│  │  Port 8000  │  │             │  │   Beat      │  │  Socket   │  │
│  └──────┬──────┘  └──────┬──────┘  └──────┬──────┘  └─────┬─────┘  │
│         │                │                │               │         │
│         ▼                ▼                ▼               ▼         │
│  ┌─────────────────────────────────────────────────────────────┐   │
│  │                    PostgreSQL + Redis                        │   │
│  └─────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────┘
```

## Assets to Protect

| Asset | Classification | Impact if Compromised |
|-------|----------------|----------------------|
| User phone numbers | PII | High - identity theft, spam |
| User names | PII | Medium - privacy violation |
| Password hashes | Credentials | High - credential stuffing |
| Access/refresh tokens | Credentials | High - account takeover |
| OTP codes | Credentials | Medium - temporary access |
| Subscription data | Business | Medium - revenue loss, privacy |
| Registered IP addresses | Network | Medium - tracking, DNS hijacking |
| DNS query logs | Operational | Low-Medium - privacy |
| ACL state | Security | High - unauthorized DNS access |
| Database credentials | Infrastructure | High - full data access |
| SMS provider credentials | Infrastructure | Medium - SMS fraud, cost |

## Threat Actors

| Actor | Motivation | Capabilities |
|-------|------------|--------------|
| External attacker | Unauthorized DNS access, data theft | Network access, automated tools |
| Malicious subscriber | Abuse DNS, escalate privileges | Valid account, API access |
| Compromised insider | Data exfiltration, sabotage | Internal network access |
| SMS provider compromise | OTP interception | SMS delivery infrastructure |

## Threat Analysis (STRIDE)

### Spoofing
| Threat | Description | Mitigation |
|--------|-------------|------------|
| T1: IP spoofing in DNS queries | Attacker spoofs source IP to bypass ACL | Default-deny ACL, validate registered IPs against subscription state |
| T2: Browser IP spoofing | User reports false observed IP via `X-Forwarded-For` | Trust only edge peer address; honor forwarded headers only from allowlisted proxies |
| T3: API impersonation | Attacker uses stolen tokens | Short-lived access tokens (15min), refresh token rotation, token revocation |
| T4: SMS OTP interception | Attacker intercepts OTP via SS7/SMS provider compromise | Rate limiting, OTP expiry (5min), one-time use, generic responses |
| T5: Recursor control socket spoofing | Unauthorized ACL reload | Bind control socket to 127.0.0.1 only, Unix socket with strict permissions |

### Tampering
| Threat | Description | Mitigation |
|--------|-------------|------------|
| T6: ACL file tampering | Attacker modifies allow-from.txt | Atomic write + validation + rename; reload only on valid file; fail closed |
| T7: Database tampering | Direct DB modification of subscriptions/IPs | Admin audit logs; periodic reconciliation detects drift |
| T8: DNS response tampering | Cache poisoning, response modification | DNSSEC validation enabled; Recursor native cache only |
| T9: OTP/code tampering | Replay or modification of OTP | Server-side hash storage; one-time use verification; constant-time comparison |
| T10: Token tampering | JWT/token modification | Signed tokens; server-side validation; refresh token rotation |

### Repudiation
| Threat | Description | Mitigation |
|--------|-------------|------------|
| T11: Admin action repudiation | Admin denies subscription/IP changes | Immutable audit log with timestamp, admin user, action, before/after state |
| T12: User action repudiation | User denies IP registration | Signed API requests; audit trail in outbox events |
| T13: DNS query repudiation | No proof of query source | Minimal query logging (aggregate only); no per-user query logs by default |

### Information Disclosure
| Threat | Description | Mitigation |
|--------|-------------|------------|
| T14: User enumeration via auth | Different responses for existing/non-existing phones | Generic responses: "If the number exists, an OTP has been sent" |
| T15: Subscription data exposure | API leaks other users' subscriptions | Row-level permissions; users see only own data |
| T16: DNS query logging | Per-query logs expose browsing | Default OFF; opt-in aggregate telemetry only; documented retention |
| T17: Secret exposure in logs | OTP, tokens, passwords in logs | Structured logging with redaction middleware |
| T18: Environment variable leakage | Secrets in process env visible to containers | Docker secrets for production; .env not in image layers |
| T19: Recursor metrics exposure | Metrics reveal internal topology | Bind metrics to private network only |

### Denial of Service
| Threat | Description | Mitigation |
|--------|-------------|------------|
| T20: DNS amplification | Open resolver used for DDoS | Default-deny ACL; no open recursion; rate limiting on Recursor |
| T21: Auth endpoint flooding | OTP/login request flood | Rate limits per IP/phone; CAPTCHA optional; exponential backoff |
| T22: API flooding | Authenticated user floods endpoints | Per-user rate limits; token bucket |
| T23: Database exhaustion | Long-running queries, connection pool exhaustion | Query timeouts; connection pooling; pagination limits |
| T24: Redis exhaustion | Celery broker/result backend overload | Separate DB numbers; TTL on results; max memory policy |
| T25: Recursor resource exhaustion | Cache/memory/CPU exhaustion | Max cache entries; cache TTL limits; worker threads; socket buffers |

### Elevation of Privilege
| Threat | Description | Mitigation |
|--------|-------------|------------|
| T26: Expired subscription DNS access | User retains DNS after expiry | Periodic reconciliation removes expired IPs; fail-closed on startup |
| T27: Quota bypass | User exceeds traffic quota | Quota enforced in eligibility check; 0 = unlimited |
| T28: Admin privilege escalation | Regular user gains admin | Django admin separated; permission checks on all mutating endpoints |
| T29: Worker privilege escalation | Compromised worker modifies ACL | Workers only write ACL files; no direct DB write for ACL; validation on reload |
| T30: Container escape | Breakout from Docker container | Non-root users; read-only rootfs where possible; capability drop |

## Attack Surface Summary

### Public Attack Surface
1. **HTTPS Frontend (443)** - Static assets, SPA
2. **HTTPS API (8000)** - `/api/v1/*` endpoints
3. **DNS UDP/TCP (53)** - Recursive resolution (ACL-filtered)

### Private Attack Surface (must not be exposed)
1. **Recursor Control Socket** - ACL reload, statistics
2. **Recursor Metrics** - Prometheus endpoint
3. **Recursor Health** - Health check endpoint
4. **PostgreSQL (5432)** - Database
5. **Redis (6379)** - Cache/broker
6. **Backend Internal API** - Worker-to-backend (if any)
7. **Celery Flower** - Monitoring (if enabled)

## Security Controls Matrix

| Control | Threats Mitigated | Implementation |
|---------|-------------------|----------------|
| Default-deny DNS ACL | T1, T20, T26 | PowerDNS Recursor `allow-from-file` |
| Atomic ACL updates | T6 | Temp file → validate → rename → reload |
| Periodic reconciliation | T6, T7, T26 | Celery beat task comparing DB ↔ applied |
| Short-lived tokens + rotation | T3, T10 | 15min access, 30day refresh, revoke on password change |
| Generic auth responses | T14 | "If number exists..." for all auth endpoints |
| Rate limiting | T4, T21, T22 | Per-IP, per-phone, per-user limits |
| DNSSEC validation | T8 | Recursor `dnssec=process` |
| Private network binding | T5, T19, T29 | Docker internal networks; 127.0.0.1 for control |
| Audit logging | T11, T12 | Django admin log + custom audit model |
| Structured log redaction | T17 | Logging filter for secrets/OTP/tokens |
| Fail-closed DNS startup | T26 | Recursor starts with empty ACL; loads only validated |
| Non-root containers | T30 | USER directive in Dockerfiles |
| Resource limits | T23, T24, T25 | Docker CPU/memory limits; Recursor cache limits |

## Residual Risks

| Risk | Likelihood | Impact | Acceptance |
|------|------------|--------|------------|
| Single-node DNS failure | Medium | High (service outage) | Documented; multi-node in production runbook |
| SMS delivery failure | Medium | Medium (auth blocked) | Console provider for dev; multiple providers in prod |
| IP registration race condition | Low | Low (temporary DNS denial) | Idempotent updates; reconciliation repair |
| Clock skew affecting OTP/token expiry | Low | Medium | NTP on all nodes; short TTLs |
| Recursor cache poisoning (upstream) | Low | High | DNSSEC validation; reputable upstreams |
| Insider threat (DB admin) | Low | High | Audit logs; principle of least privilege |

## Security Testing Requirements

1. **ACL Enforcement**: Verify queries from non-allowed IPs are REFUSED
2. **Token Validation**: Expired/revoked tokens rejected
3. **Rate Limits**: OTP/request limits enforced
4. **DNSSEC**: Validating resolver behavior
5. **Reconciliation**: Drift detection and repair
6. **Fail-closed**: Recursor startup without ACL file
7. **Log Redaction**: No secrets in structured logs
8. **Admin Audit**: All subscription/IP changes logged