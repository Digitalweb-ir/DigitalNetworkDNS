# DigitalDNS

DigitalDNS is a private DNS resolver service for subscribers. The repository is a monorepo with four independently built services (`backend`, `frontend`, `dns`, `deploy`) and one root `.env` file consumed by Docker Compose.

## Repository map

- `backend/`: Django, Django REST Framework, PostgreSQL, Redis, Celery, typed OpenAPI.
- `frontend/`: mobile-first Next.js app, TypeScript, Tailwind, shadcn/ui, generated API types.
- `dns/`: PowerDNS Recursor configuration and a safe, observable whitelist synchronization worker/interface.
- `deploy/`: Compose, installer/updater script, operational documentation and deployment templates.
- `docs/`: architecture decisions, API contracts, threat model and implementation checklist.

## Development

Copy `.env.example` to `.env`, fill required secrets, then use the Compose commands documented in `deploy/README.md`. Never commit `.env` or production secrets. Read `CLAUDE.md` before making implementation changes; it defines requirements and acceptance criteria for Claude Code.

## Important DNS boundary

The resolver is private. It must never run as an unrestricted public recursive resolver. Only source IPs associated with currently active subscriptions may query it. Keep the DNS control/metrics interfaces private, do not expose the Recursor web API publicly, and do not trust client IP headers except from explicitly trusted proxies.

## Quick Installation

For easy instalation

```bash
sudo bash -c "$(curl -sL https://github.com/Digitalweb-ir/DigitalNetworkDNS/raw/main/digitaldns.sh)" @ install
```