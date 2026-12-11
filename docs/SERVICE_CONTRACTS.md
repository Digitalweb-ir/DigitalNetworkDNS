# Service Contracts - DigitalDNS

## Overview

This document defines the contracts between services in the DigitalDNS system, including API interfaces, event schemas, data flows, and integration points.

---

## 1. API Contracts (Backend ↔ Frontend)

### 1.1 Base Configuration
- **Base URL**: `{API_PUBLIC_URL}/api/v1`
- **Authentication**: Bearer token (access token)
- **Content-Type**: `application/json`
- **Versioning**: URL path prefix `/api/v1`

### 1.2 Standard Response Envelope

```json
{
  "success": true,
  "data": {},
  "meta": {}
}
```

```json
{
  "success": false,
  "error": {
    "code": "ERROR_CODE",
    "message": "Human-readable message",
    "details": {}
  }
}
```

### 1.3 Error Codes

| Code | HTTP Status | Description |
|------|-------------|-------------|
| `VALIDATION_ERROR` | 400 | Request validation failed |
| `AUTHENTICATION_REQUIRED` | 401 | No valid token provided |
| `TOKEN_EXPIRED` | 401 | Access token expired |
| `TOKEN_REVOKED` | 401 | Token revoked (password change, logout) |
| `FORBIDDEN` | 403 | Insufficient permissions |
| `NOT_FOUND` | 404 | Resource not found |
| `RATE_LIMITED` | 429 | Too many requests |
| `CONFLICT` | 409 | Resource conflict (e.g., duplicate IP) |
| `SERVER_ERROR` | 500 | Internal server error |
| `SERVICE_UNAVAILABLE` | 503 | Dependent service unavailable |

### 1.4 Auth Endpoints

#### GET /api/v1/auth/methods
Discover available authentication methods for a phone number.

**Request:**
```
GET /api/v1/auth/methods?phone=09123456789
```

**Response 200:**
```json
{
  "success": true,
  "data": {
    "phone": "09123456789",
    "has_password": true,
    "methods": ["password", "otp"],
    "requires_profile_completion": false
  }
}
```

#### POST /api/v1/auth/login
Password-based login.

**Request:**
```json
{
  "phone": "09123456789",
  "password": "userpassword"
}
```

**Response 200:**
```json
{
  "success": true,
  "data": {
    "access_token": "eyJ...",
    "refresh_token": "eyJ...",
    "access_expires_in": 900,
    "refresh_expires_in": 2592000,
    "user": {
      "id": "uuid",
      "phone": "09123456789",
      "first_name": "Ali",
      "last_name": "Ahmadi",
      "phone_verified": true,
      "profile_complete": true
    }
  }
}
```

#### POST /api/v1/auth/otp/request
Request OTP via SMS.

**Request:**
```json
{
  "phone": "09123456789"
}
```

**Response 200** (always same response for anti-enumeration):
```json
{
  "success": true,
  "data": {
    "message": "If the number exists, an OTP has been sent",
    "expires_in": 300,
    "resend_cooldown": 60
  }
}
```

#### POST /api/v1/auth/otp/verify
Verify OTP and complete login/registration.

**Request:**
```json
{
  "phone": "09123456789",
  "code": "123456"
}
```

**Response 200 (existing user):**
```json
{
  "success": true,
  "data": {
    "access_token": "eyJ...",
    "refresh_token": "eyJ...",
    "access_expires_in": 900,
    "refresh_expires_in": 2592000,
    "user": {
      "id": "uuid",
      "phone": "09123456789",
      "first_name": "Ali",
      "last_name": "Ahmadi",
      "phone_verified": true,
      "profile_complete": true
    }
  }
}
```

**Response 200 (new user - needs profile):**
```json
{
  "success": true,
  "data": {
    "access_token": "eyJ...",
    "refresh_token": "eyJ...",
    "access_expires_in": 900,
    "refresh_expires_in": 2592000,
    "user": {
      "id": "uuid",
      "phone": "09123456789",
      "first_name": "",
      "last_name": "",
      "phone_verified": true,
      "profile_complete": false
    },
    "requires_profile_completion": true
  }
}
```

#### POST /api/v1/auth/profile/complete
Complete profile for new users after OTP verification.

**Request:**
```json
{
  "first_name": "Ali",
  "last_name": "Ahmadi",
  "password": "optional_password"
}
```

**Response 200:**
```json
{
  "success": true,
  "data": {
    "user": {
      "id": "uuid",
      "phone": "09123456789",
      "first_name": "Ali",
      "last_name": "Ahmadi",
      "phone_verified": true,
      "profile_complete": true
    }
  }
}
```

#### POST /api/v1/auth/refresh
Refresh access token using refresh token.

**Request:**
```json
{
  "refresh_token": "eyJ..."
}
```

**Response 200:**
```json
{
  "success": true,
  "data": {
    "access_token": "eyJ...",
    "access_expires_in": 900
  }
}
```

#### POST /api/v1/auth/revoke
Revoke refresh token (logout).

**Request:**
```json
{
  "refresh_token": "eyJ..."
}
```

**Response 200:**
```json
{
  "success": true,
  "data": { "message": "Token revoked" }
}
```

### 1.5 Dashboard & IP Endpoints

#### GET /api/v1/dashboard
Authenticated user dashboard data.

**Headers:** `Authorization: Bearer <access_token>`

**Response 200:**
```json
{
  "success": true,
  "data": {
    "user": {
      "id": "uuid",
      "phone": "09123456789",
      "first_name": "Ali",
      "last_name": "Ahmadi",
      "phone_verified": true,
      "profile_complete": true
    },
    "subscription": {
      "id": "uuid",
      "status": "active",
      "expires_at": "2025-12-31T23:59:59Z",
      "traffic_quota_gb": 100,
      "traffic_used_gb": 25,
      "is_unlimited": false
    },
    "observed_ip": "203.0.113.45",
    "registered_ip": "203.0.113.45",
    "ip_match": true,
    "registration_needed": false
  }
}
```

#### GET /api/v1/ip/status
Current IP registration status.

**Headers:** `Authorization: Bearer <access_token>`

**Response 200:**
```json
{
  "success": true,
  "data": {
    "observed_ip": "203.0.113.45",
    "registered_ip": "203.0.113.45",
    "ip_match": true,
    "registration_needed": false,
    "eligible": true,
    "subscription_active": true
  }
}
```

#### POST /api/v1/ip/register
Register observed IP for DNS access.

**Headers:** `Authorization: Bearer <access_token>`

**Request:**
```json
{
  "ip": "203.0.113.45"
}
```

**Response 200:**
```json
{
  "success": true,
  "data": {
    "registered_ip": "203.0.113.45",
    "registered_at": "2025-01-15T10:30:00Z",
    "message": "IP registered successfully. DNS access will be available within 30 seconds."
  }
}
```

**Response 409 (conflict - already registered):**
```json
{
  "success": false,
  "error": {
    "code": "CONFLICT",
    "message": "This IP is already registered to your account",
    "details": { "registered_ip": "203.0.113.45" }
  }
}
```

**Response 400 (invalid IP):**
```json
{
  "success": false,
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "Invalid IP address",
    "details": { "ip": "Must be a valid public IPv4 or IPv6 address" }
  }
}
```

### 1.6 Subscription Endpoint

#### GET /api/v1/subscription
Current user's subscription details.

**Headers:** `Authorization: Bearer <access_token>`

**Response 200:**
```json
{
  "success": true,
  "data": {
    "id": "uuid",
    "status": "active",
    "expires_at": "2025-12-31T23:59:59Z",
    "traffic_quota_gb": 100,
    "traffic_used_gb": 25,
    "is_unlimited": false,
    "created_at": "2025-01-01T00:00:00Z",
    "updated_at": "2025-01-15T10:30:00Z"
  }
}
```

**Response 404 (no subscription):**
```json
{
  "success": false,
  "error": {
    "code": "NOT_FOUND",
    "message": "No subscription found for this user"
  }
}
```

### 1.7 Public Stats Endpoint

#### GET /api/v1/stats
Public aggregate service statistics (no auth required).

**Response 200:**
```json
{
  "success": true,
  "data": {
    "total_subscribers": 1250,
    "active_subscribers": 1180,
    "total_registered_ips": 1180,
    "dns_queries_24h": 2500000,
    "cache_hit_rate": 0.87,
    "uptime_percentage": 99.9
  }
}
```

---

## 2. Event Contracts (Backend ↔ Workers)

### 2.1 Outbox Event Schema

All events are stored in `ACLOutboxEvent` table and published to Redis stream for workers.

```json
{
  "id": "uuid",
  "event_type": "IP_REGISTERED | IP_UNREGISTERED | SUBSCRIPTION_CREATED | SUBSCRIPTION_UPDATED | SUBSCRIPTION_EXPIRED | USER_DELETED",
  "payload": {},
  "created_at": "2025-01-15T10:30:00Z",
  "processed_at": null,
  "retry_count": 0,
  "last_error": null
}
```

### 2.2 Event Payloads

#### IP_REGISTERED
```json
{
  "user_id": "uuid",
  "ip_address": "203.0.113.45",
  "ip_version": 4,
  "registered_at": "2025-01-15T10:30:00Z"
}
```

#### IP_UNREGISTERED
```json
{
  "user_id": "uuid",
  "ip_address": "203.0.113.45",
  "ip_version": 4,
  "unregistered_at": "2025-01-15T10:30:00Z"
}
```

#### SUBSCRIPTION_CREATED
```json
{
  "subscription_id": "uuid",
  "user_id": "uuid",
  "expires_at": "2025-12-31T23:59:59Z",
  "traffic_quota_gb": 100,
  "status": "active"
}
```

#### SUBSCRIPTION_UPDATED
```json
{
  "subscription_id": "uuid",
  "user_id": "uuid",
  "expires_at": "2025-12-31T23:59:59Z",
  "traffic_quota_gb": 200,
  "status": "active",
  "changed_fields": ["traffic_quota_gb"]
}
```

#### SUBSCRIPTION_EXPIRED
```json
{
  "subscription_id": "uuid",
  "user_id": "uuid",
  "expired_at": "2025-12-31T23:59:59Z"
}
```

#### USER_DELETED
```json
{
  "user_id": "uuid",
  "deleted_at": "2025-01-15T10:30:00Z"
}
```

---

## 3. Data Contracts (Database Schema)

### 3.1 Users Table
```sql
CREATE TABLE users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    phone VARCHAR(20) UNIQUE NOT NULL,  -- E.164 format: +989123456789
    password_hash VARCHAR(128),         -- Argon2id hash, nullable for OTP-only users
    first_name VARCHAR(100) DEFAULT '',
    last_name VARCHAR(100) DEFAULT '',
    phone_verified BOOLEAN DEFAULT FALSE,
    profile_complete BOOLEAN DEFAULT FALSE,
    is_active BOOLEAN DEFAULT TRUE,
    date_joined TIMESTAMPTZ DEFAULT NOW(),
    last_login TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);
```

### 3.2 Subscriptions Table
```sql
CREATE TABLE subscriptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES users(id) ON DELETE CASCADE,
    status VARCHAR(20) DEFAULT 'active',  -- active, expired, cancelled
    expires_at TIMESTAMPTZ NOT NULL,
    traffic_quota_gb BIGINT DEFAULT 0,    -- 0 = unlimited
    traffic_used_gb BIGINT DEFAULT 0,
    admin_notes TEXT DEFAULT '',
    created_by_admin_id UUID REFERENCES users(id),
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE(user_id)  -- One active subscription per user
);
```

### 3.3 Registered IPs Table
```sql
CREATE TABLE registered_ips (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES users(id) ON DELETE CASCADE,
    ip_address INET NOT NULL,  -- Stores both IPv4 and IPv6
    ip_version SMALLINT NOT NULL CHECK (ip_version IN (4, 6)),
    registered_at TIMESTAMPTZ DEFAULT NOW(),
    verified_at TIMESTAMPTZ,   -- When backend verified ownership
    is_active BOOLEAN DEFAULT TRUE,
    UNIQUE(user_id, ip_address)
);
```

### 3.4 OTP Table
```sql
CREATE TABLE otp_codes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    phone VARCHAR(20) NOT NULL,
    code_hash VARCHAR(128) NOT NULL,  -- Argon2id hash of the 6-digit code
    purpose VARCHAR(20) DEFAULT 'login',  -- login, registration
    expires_at TIMESTAMPTZ NOT NULL,
    attempts SMALLINT DEFAULT 0,
    max_attempts SMALLINT DEFAULT 5,
    used BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    INDEX (phone, purpose)
);
```

### 3.5 Refresh Tokens Table
```sql
CREATE TABLE refresh_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES users(id) ON DELETE CASCADE,
    token_hash VARCHAR(128) NOT NULL,  -- Argon2id hash
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ,
    replaced_by_token_id UUID REFERENCES refresh_tokens(id),
    user_agent TEXT,
    ip_address INET,
    created_at TIMESTAMPTZ DEFAULT NOW()
);
```

### 3.6 ACL Outbox Events Table
```sql
CREATE TABLE acl_outbox_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    event_type VARCHAR(50) NOT NULL,
    payload JSONB NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    processed_at TIMESTAMPTZ,
    retry_count SMALLINT DEFAULT 0,
    max_retries SMALLINT DEFAULT 10,
    last_error TEXT,
    INDEX (processed_at, created_at)
);
```

### 3.7 Audit Log Table
```sql
CREATE TABLE audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    admin_user_id UUID REFERENCES users(id),
    action VARCHAR(50) NOT NULL,  -- subscription_create, subscription_update, ip_register, etc.
    target_type VARCHAR(50),      -- subscription, registered_ip, user
    target_id UUID,
    before_state JSONB,
    after_state JSONB,
    ip_address INET,
    user_agent TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    INDEX (admin_user_id, created_at),
    INDEX (target_type, target_id)
);
```

---

## 4. DNS Resolver Contracts

### 4.1 ACL File Format (`/var/lib/digitaldns/dns/allow-from.txt`)

One CIDR per line, IPv4 and IPv6 supported:
```
# Generated at 2025-01-15T10:30:00Z
# Total entries: 1180
203.0.113.45/32
2001:db8::1/128
198.51.100.0/24
```

### 4.2 Recursor Configuration Template

Key settings (from environment):
- `allow-from-file`: Path to ACL file
- `local-address`: DNS_LISTEN_ADDRESS (0.0.0.0 for public, :: for IPv6)
- `local-port`: DNS_CONTAINER_PORT (53)
- `control-socket`: DNS_CONTROL_LISTEN (127.0.0.1)
- `control-port`: 5199 (internal)
- `webserver`: yes (for metrics/health on private interface)
- `webserver-address`: 127.0.0.1
- `webserver-port`: 8083
- `webserver-password`: (from env, required)
- `dnssec`: DNSSEC_VALIDATION (process)
- `max-cache-entries`: DNS_MAX_CACHE_ENTRIES
- `max-cache-ttl`: DNS_MAX_CACHE_TTL
- `refresh-on-ttl-percent`: DNS_REFRESH_ON_TTL_PERCENT

### 4.3 Control Commands

| Command | Description |
|---------|-------------|
| `rec_control reload-acls` | Reload ACL file |
| `rec_control get-acls` | Show current ACLs |
| `rec_control ping` | Health check |
| `rec_control dump-cache` | Dump cache stats |

---

## 5. Infrastructure Contracts

### 5.1 Docker Networks

| Network | Services | Purpose |
|---------|----------|---------|
| `frontend` | frontend, backend | Public HTTPS traffic |
| `backend` | backend, workers, scheduler, postgres, redis | Internal API, DB, queue |
| `dns` | dns-recursor, backend (for ACL writes) | DNS control, ACL file sync |
| `monitoring` | (future) prometheus, grafana | Metrics scraping |

### 5.2 Docker Volumes

| Volume | Mount Path | Purpose |
|--------|------------|---------|
| `postgres_data` | /var/lib/postgresql/data | PostgreSQL persistence |
| `redis_data` | /data | Redis persistence |
| `dns_data` | /var/lib/digitaldns/dns | ACL files, Recursor cache |
| `backend_media` | /app/media | Django media files |
| `backend_static` | /app/static | Django static files |
| `logs` | /var/log/digitaldns | Application logs |

### 5.3 Environment Variables (from .env)

See `.env.example` for complete list. Key categories:
- **Project**: COMPOSE_PROJECT_NAME, APP_ENV, APP_DOMAIN
- **URLs**: PUBLIC_BASE_URL, API_PUBLIC_URL
- **Images**: BACKEND_IMAGE, FRONTEND_IMAGE, DNS_IMAGE
- **Paths**: INSTALL_DIR, DATA_DIR
- **Django**: DJANGO_SECRET_KEY, DEBUG, ALLOWED_HOSTS, DATABASE_URL, REDIS_URL
- **Auth**: Token TTLs, OTP settings
- **SMS**: SMS_PROVIDER, provider credentials
- **Frontend**: NEXT_PUBLIC_* variables
- **DNS**: Listener, ACL file, cache, DNSSEC, metrics
- **Observability**: TZ, LOG_RETENTION_DAYS, BACKUP_RETENTION_DAYS

---

## 6. Deployment Contracts

### 6.1 Installer Commands

```bash
digitaldns install      # Initial setup: deps check, .env creation, dirs, self-install
digitaldns up           # Start all services (docker compose up -d)
digitaldns down         # Stop services (docker compose down)
digitaldns restart      # Restart services
digitaldns status       # Show service status
digitaldns logs [svc]   # Show logs (all or specific service)
digitaldns backup       # Create database backup
digitaldns restore      # Restore from backup (with confirmation)
digitaldns destroy      # DESTRUCTIVE: remove all data (with confirmation + backup)
```

### 6.2 Health Checks

| Service | Endpoint | Expected Response |
|---------|----------|-------------------|
| Frontend | GET /health | 200 OK |
| Backend | GET /api/v1/health | 200 OK, {"status": "healthy"} |
| Backend | GET /api/v1/ready | 200 OK if DB+Redis reachable |
| Workers | Celery ping | Worker responds |
| Scheduler | Celery beat alive | Beat process running |
| PostgreSQL | pg_isready | accepting connections |
| Redis | PING | PONG |
| DNS Recursor | rec_control ping | OK |
| DNS Recursor | GET /metrics (private) | Prometheus metrics |
| DNS Recursor | GET /health (private) | 200 OK |

---

## 7. Integration Flow Summary

### 7.1 User Registration & IP Registration Flow
```
1. Frontend → POST /api/v1/auth/otp/request (phone)
2. Backend → Creates OTP, sends via SMS provider
3. Frontend → POST /api/v1/auth/otp/verify (phone, code)
4. Backend → Verifies OTP, creates user if new, returns tokens
5. Frontend → POST /api/v1/auth/profile/complete (if new user)
6. Frontend → GET /api/v1/dashboard (shows observed IP)
7. Frontend → POST /api/v1/ip/register (ip)
8. Backend → Validates IP, creates RegisteredIP, emits IP_REGISTERED event
9. Worker → Consumes event, regenerates ACL file, reloads Recursor
10. Recursor → Allows DNS queries from registered IP
```

### 7.2 Subscription Expiry Flow
```
1. Scheduler (daily) → Checks expired subscriptions
2. Backend → Marks subscription expired, emits SUBSCRIPTION_EXPIRED events for each IP
3. Worker → Consumes events, removes IPs from ACL, reloads Recursor
4. Recursor → Stops allowing queries from expired user's IPs
```

### 7.3 Periodic Reconciliation Flow
```
1. Scheduler (every 5 min) → Triggers reconciliation task
2. Worker → Queries all eligible IPs from DB (active sub, not expired, quota OK)
3. Worker → Reads current ACL file
4. Worker → Computes diff (additions, removals)
5. Worker → If changes: writes new ACL file atomically, validates, reloads Recursor
6. Worker → Logs reconciliation result (added/removed count, any errors)
```

---

## 8. Version Compatibility

| Component | Version Constraint |
|-----------|-------------------|
| Python | >=3.11, <3.13 |
| Django | >=5.0, <6.0 |
| Django REST Framework | >=3.15, <4.0 |
| Celery | >=5.3, <6.0 |
| PostgreSQL | >=15, <17 |
| Redis | >=7.0, <8.0 |
| PowerDNS Recursor | 5.1.x |
| Node.js | >=20 LTS |
| Next.js | >=14, <15 |
| React | >=18, <19 |
| TypeScript | >=5.0, <6.0 |

---

## 9. Change Management

- API version in URL path (`/api/v1/`)
- Breaking changes require new version (`/api/v2/`)
- Event schema changes: add optional fields only, never remove required
- Database migrations: forward-only, tested in CI
- Configuration: environment variables only, no config files in images