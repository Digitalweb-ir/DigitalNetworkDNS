# Implementation Plan - DigitalDNS

## Phase 1: Architecture, Threat Model, Service Contracts, and Compose Structure

### 1.1 Architecture Documentation
- [ ] Complete threat model document
- [ ] Define service contracts (API, events, data flows)
- [ ] Document technical decisions (database schema, caching, DNS, security)
- [ ] Define Compose structure with all services

### 1.2 Core Infrastructure
- [ ] Create root docker-compose.yml with all services
- [ ] Create .env.example with all required variables
- [ ] Define network topology (private vs public)
- [ ] Define volume mounts for persistent data

### 1.3 DNS Resolver Configuration
- [ ] PowerDNS Recursor configuration template
- [ ] ACL file generation mechanism
- [ ] Control socket configuration
- [ ] Metrics and health endpoints

### 1.4 Backend Foundation
- [ ] Django project structure
- [ ] Requirements.txt / pyproject.toml
- [ ] Dockerfile for backend
- [ ] Base settings with environment-driven configuration

### 1.5 Frontend Foundation
- [ ] Next.js project structure
- [ ] Package.json with dependencies
- [ ] Dockerfile for frontend
- [ ] Tailwind CSS + shadcn/ui setup

### 1.6 Deploy/Installer Foundation
- [ ] Installer script structure
- [ ] Compose wrapper scripts
- [ ] Health check scripts

---

## Phase 2: Backend Models, Admin, Auth, SMS Adapter, API and OpenAPI

### 2.1 Database Models
- [ ] User model (phone, password hash, names, verification status)
- [ ] Subscription model (user, expiry, quota, traffic_used, admin_created)
- [ ] RegisteredIP model (user, ip_address, registered_at, verified)
- [ ] OTP model (phone, code_hash, expires_at, attempts, used)
- [ ] ACLOutboxEvent model (event_type, payload, processed_at, retry_count)

### 2.2 Django Admin
- [ ] User admin with subscription inline
- [ ] Subscription admin with clear expired/active status
- [ ] RegisteredIP admin
- [ ] Audit log for admin actions

### 2.3 SMS Provider Interface
- [ ] Abstract SMSProvider base class
- [ ] Console provider (development)
- [ ] Melipayamak provider (production)
- [ ] Provider factory/registry

### 2.4 Authentication API
- [ ] Auth method discovery endpoint
- [ ] Password login endpoint
- [ ] OTP request endpoint (rate limited)
- [ ] OTP verification endpoint
- [ ] Profile completion endpoint (first/last name, optional password)
- [ ] Token refresh/revoke endpoints
- [ ] Session/token rotation

### 2.5 IP Registration API
- [ ] Observed IP registration endpoint
- [ ] IP validation (canonical IPv4/IPv6, no private/reserved)
- [ ] Idempotent updates
- [ ] Ownership enforcement

### 2.6 Dashboard & Stats API
- [ ] Authenticated dashboard endpoint
- [ ] Current user subscription endpoint
- [ ] Observed IP / registered IP status
- [ ] Public aggregate service stats (privacy-safe)

### 2.7 OpenAPI Generation
- [ ] drf-spectacular configuration
- [ ] Explicit serializers for all endpoints
- [ ] Generated schema export

---

## Phase 3: Durable DNS Entitlement/ACL Reconciliation and Recursor Configuration

### 3.1 ACL Reconciliation Worker
- [ ] Celery worker for processing outbox events
- [ ] Idempotent event handlers
- [ ] ACL file generation (IPv4/IPv6)
- [ ] Atomic file write + validation + reload

### 3.2 Periodic Reconciliation
- [ ] Celery beat scheduled task
- [ ] Full state comparison (DB vs applied ACL)
- [ ] Drift detection and repair
- [ ] Alerting on failures

### 3.3 PowerDNS Recursor Integration
- [ ] recursor.conf template with environment variables
- [ ] ACL file path configuration
- [ ] Control socket for reload (rec_control)
- [ ] Health check endpoint
- [ ] Metrics export (Prometheus)

### 3.4 DNS Security
- [ ] Default-deny ACL enforcement
- [ ] Private network binding for control/metrics
- [ ] UDP/TCP 53 public listener
- [ ] DNSSEC validation enabled
- [ ] Query logging privacy controls

---

## Phase 4: Frontend Onboarding/Auth/Dashboard and Generated API Client

### 4.1 Project Setup
- [ ] Next.js 14+ with App Router
- [ ] TypeScript strict mode
- [ ] Tailwind CSS configuration
- [ ] shadcn/ui component library
- [ ] Theme provider (light/dark/system)

### 4.2 API Client Generation
- [ ] OpenAPI TypeScript codegen script
- [ ] Generated types and client
- [ ] CI integration for schema validation

### 4.3 Onboarding Flow
- [ ] Onboarding slides component
- [ ] Skip/complete persistence
- [ ] Responsive mobile-first layout

### 4.4 Authentication Flow
- [ ] Phone number input (Iranian format)
- [ ] Auth method discovery
- [ ] Password login form
- [ ] OTP request/verify forms
- [ ] Profile completion (first/last name, optional password)
- [ ] Token storage (secure httpOnly cookies or secure storage)

### 4.5 Dashboard
- [ ] Subscription status display (active/expired, quota)
- [ ] Current observed IP
- [ ] Registered IP
- [ ] IP registration action (when needed)
- [ ] Service statistics
- [ ] Responsive layout

### 4.6 Accessibility & UX
- [ ] ARIA attributes
- [ ] Focus management
- [ ] Error states
- [ ] Loading states
- [ ] RTL support for Persian

---

## Phase 5: Compose, Installer, Observability, Backup/Restore, Production Runbook

### 5.1 Docker Compose Production
- [ ] Production docker-compose.yml
- [ ] Development docker-compose.override.yml
- [ ] Service health checks
- [ ] Resource limits
- [ ] Restart policies
- [ ] Network isolation

### 5.2 Installer Script
- [ ] Dependency checks (docker, compose plugin, jq)
- [ ] OS/sudo detection
- [ ] Configurable install directory (/opt/digitaldns)
- [ ] Data directory (/var/lib/digitaldns)
- [ ] Docker mirror placeholder
- [ ] .env creation from .env.example
- [ ] Self-install to /usr/local/bin/digitaldns
- [ ] Commands: install, up, down, restart, status, logs
- [ ] Destructive data removal with confirmation + backup

### 5.3 Observability
- [ ] Structured logging (JSON)
- [ ] Secret/OTP/token redaction
- [ ] Prometheus metrics endpoints
- [ ] Health/readiness checks for all services
- [ ] Log retention configuration

### 5.4 Backup/Restore
- [ ] PostgreSQL backup script (pg_dump)
- [ ] Backup retention
- [ ] Restore procedure documentation
- [ ] Automated backup via cron/systemd

### 5.5 Production Runbook
- [ ] Deployment guide
- [ ] Upgrade/rollback procedure
- [ ] Firewall rules documentation
- [ ] Multi-node DNS deployment guide
- [ ] Known single-node limitations
- [ ] Secrets management

---

## Phase 6: End-to-End Verification, Security Review, Deployment Rehearsal

### 6.1 Build & Type Checks
- [ ] Backend: lint (ruff), type-check (mypy), tests
- [ ] Frontend: lint (eslint), type-check (tsc), build
- [ ] DNS: configuration validation
- [ ] Deploy: script syntax checks

### 6.2 Integration Tests
- [ ] Full stack startup from .env
- [ ] Auth flow (password + OTP)
- [ ] IP registration and ACL propagation
- [ ] DNS query from allowed/denied IPs
- [ ] Subscription expiry handling
- [ ] Reconciliation after failure

### 6.3 Security Review
- [ ] Threat model validation
- [ ] ACL default-deny verification
- [ ] Rate limiting verification
- [ ] Secret handling audit
- [ ] DNS security (no open resolver)

### 6.4 Documentation Finalization
- [ ] Update IMPLEMENTATION_STATUS.md with final results
- [ ] All commands run and results documented
- [ ] Remaining risks documented