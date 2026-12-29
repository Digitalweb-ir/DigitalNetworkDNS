# Architecture and service contracts

## Runtime layout

Compose runs separate `frontend`, `backend` API, Celery worker, Celery beat/scheduler, PostgreSQL, Redis, dnsdist public DNS edge, and PowerDNS Recursor internal resolver services. Nginx owns web 80/443; dnsdist owns public Do53 UDP/TCP 53 and direct DoT/DoQ 853. DoH uses the `dns.digitaldns.net` SNI route through Nginx only when the production certificate/edge binding is configured. Recursor has no published host ports and accepts only the internal dnsdist network. PostgreSQL, Redis, worker, scheduler, Recursor control/metrics, and dnsdist console/metrics stay private. Production should place multiple dnsdist/Recursor nodes behind suitable external UDP/TCP load balancing and reconcile the same desired ACL state to each edge.

## Source of truth and event flow

PostgreSQL owns users, verified phone numbers, subscriptions, registered IP addresses, and desired DNS entitlements. An IP/subscription transaction records an outbox event. Workers consume events idempotently and update desired ACL state. A scheduled reconciler periodically compares the complete eligible-IP set with each DNS node's applied state. ACL artifacts are generated in a temporary file, validated, atomically renamed, and reloaded; failed validation/reload keeps the prior working state and raises an alert.

Eligibility is derived, never manually trusted: subscription is active, current time is before expiry, quota policy permits service, and the IP belongs to the user's verified registration. Quota zero means unlimited. If a subscription expires while a worker is unavailable, periodic reconciliation removes the IP. Admin actions are audited.

## DNS security and performance

Use PowerDNS Recursor as a recursive resolver, not an authoritative server. Default-deny source ACLs are the enforcement point. Bind/manage control interfaces privately. Support UDP and TCP DNS; test both, IPv4 and IPv6, DNSSEC, cache hit behavior, and ACL revocation. Do not expose Recursor as an open resolver at any point in startup or deployment. Rate limiting and abuse controls must be evaluated with legitimate high-volume client behavior. Preserve upstream TTL and DNSSEC semantics. Tune native record and packet caches, worker threads, socket buffers and file descriptors with load measurements and capacity limits. Monitor latency percentiles, query rate, cache hit rates, upstream failures, drops, ACL reload failures, memory and CPU.

## Trust boundaries

The browser may report an observed IP, but the backend should compare it with the peer address seen at its trusted edge when possible. Forwarded address headers are honored only from configured proxy addresses. Validate public/global unicast addresses and explicitly decide policy for private, loopback, link-local, multicast, and reserved ranges. Users may register only their own observed address. NAT means a single public IP can represent many devices; document this consequence. Dynamic IP changes require re-registration. DNS source ACL is not user identity or encryption.

## API and frontend contract

REST API version prefix `/api/v1`. Generate OpenAPI from serializers and view schemas. CI should export the schema and regenerate the TypeScript client/types; fail on stale generated output. Responses use a consistent envelope/error shape and explicit nullable/optional fields. Public statistics are aggregate and privacy-safe. Authentication endpoints are rate-limited and OTP responses do not leak account existence.

## Deployment source repositories

Production Compose pulls prebuilt images from the configured registry; DNS image sources live in the ignored root folders `dns-recursor/` and `dns-dist/` and are built/pushed separately. Local-only build overrides are separate from production Compose. Use immutable image references for production and document required build credentials and supply-chain controls.
