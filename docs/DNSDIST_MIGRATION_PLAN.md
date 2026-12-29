# dnsdist edge migration

## Target topology

```text
client -> dnsdist (public edge) -> PowerDNS Recursor (dns_internal only)
```

`dnsdist` is the only public DNS listener. Recursor has no Compose `ports:` entries and accepts only the `dns_internal` network CIDR. Subscriber ACL is owned by dnsdist and is loaded from the generated `/var/lib/digitaldns/dns/allow-from.txt`; Recursor never consumes that subscriber ACL.

## Pinned images checked 2026-12-29

- Recursor: `powerdns/pdns-recursor-54:5.4.9@sha256:6c79f7d1677454b68add3d12ba8d5dfe5005c474010632f2d392eb9bfaf9f34e` (linux/amd64 `sha256:1f107c41fb633b931b193ba03f743937a60b8b7b903926c55a3a6a10d17c14b6`, linux/arm64 `sha256:5331934416952d5c45d5afde44f83cdd71bfaeac46316177bb9c54eda45029f3`).
- dnsdist: `powerdns/dnsdist-21:2.1.4@sha256:ec1347acec79e331b70516ca34a97f19f9f7e193fdd0010431278a9c21817d23` (linux/amd64 `sha256:421a213fadb238ff8927d193676de14e6308fcaa97dbdfaea1433c2fd301c5b1`, linux/arm64 `sha256:857be87f2d960fd1077f75175c1c37db1af6260ab80a214f73e5c869a997974d`).

Sources: official image registries `https://hub.docker.com/r/powerdns/pdns-recursor-54/tags` and `https://hub.docker.com/r/powerdns/dnsdist-21/tags`; dnsdist docs `https://www.dnsdist.org/reference/config.html` and `https://www.dnsdist.org/guides/dns-over-quic.html`.

## Protocols and ports

- Do53 UDP/TCP 53: direct dnsdist public edge.
- DoT TCP 853: direct dnsdist, opt-in after certificate validation.
- DoQ UDP 853: direct dnsdist, opt-in after certificate validation.
- DoH TCP 443: Nginx owns host 443. Nginx `stream` + `ssl_preread` routes SNI `DNS_PUBLIC_HOSTNAME` to dnsdist, emitting PROXY protocol v2. dnsdist listens on the edge address at 9443 with `enableProxyProtocol` and applies the ACL to the proxied source IP. Website/API SNI stays on Nginx's internal TLS listener.
- DoT and DoQ are direct dnsdist listeners on 853; they are not routed through Nginx and therefore preserve the real client source address directly.

Certificates are provisioned outside the containers with ESSL into `${DATA_DIR}/certs/<domain>/`; Nginx mounts this directory read-only and dnsdist mounts it read-only. ESSL takes an email, one or more domains and a base destination directory, then creates a domain subdirectory containing `fullchain.pem` and `privkey.pem`. No certificate issuance/renewal runs inside the Nginx container. Reload behavior after external certificate replacement is a later step and is not claimed here.

A dedicated public DNS IP or verified SNI edge is required before enabling DoH production. Do not bind dnsdist DoH 443 on the same wildcard host IP as Nginx.

## ACL/reload

Backend worker remains the durable source of truth. It writes ACL atomically and creates `dnsdist-control/reload-acls.request.json`; the dnsdist watcher validates exact `/32`/`/128` global entries and invokes encrypted loopback console `setACLFromFile()` with `dnsdist -C client.conf -e`. Console is bound to `127.0.0.1:5199`, key is a runtime file, and no console port or Docker socket is exposed. Failed reload keeps/restores last-known-good ACL and outbox/reconciliation retries.

## Current verification and blockers

Verified locally:

- official images pulled and exact manifest/architecture digests recorded;
- dnsdist 2.1.4 reports DoT, DoH and DoQ support and accepts `--check-config`;
- dnsdist config check passes for empty ACL/default deny;
- Recursor 5.4.9 YAML config check passes for internal-only `incoming.allow_from`;
- custom Recursor and dnsdist images build locally;
- Compose static check passes: Recursor has no `ports`, Recursor only has `dns_internal`, dnsdist has `dns_edge`;
- Nginx config check passes with a temporary self-signed certificate for SNI stream syntax;
- isolated Recursor + dnsdist runtime starts; dnsdist sees the downstream healthy, loads ACL, and accepts a durable request/result ACL reload through its encrypted loopback console without restart;
- DNS service sources are split into root folders `dns-recursor/` and `dns-dist/`, both ignored by Git as independent image-build sources; production Compose only references the pushed image names.

Not yet run: complete Compose runtime with real backend/Postgres/Redis, public UDP/TCP/DoT/DoH/DoQ client tests, malformed ACL rollback, expired subscription removal, DNSSEC/cache metrics, certificate renewal/reload, IPv6, and firewall validation. Therefore this migration is not production-ready yet.
