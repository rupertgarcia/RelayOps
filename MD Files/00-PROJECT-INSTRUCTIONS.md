# Paste this into: Project > Set custom instructions

# Project: RelayOps

## What it is
A multi-tenant, real-time service operations platform for repair shops and
maintenance companies: customer requests, technician assignments, repair
workflows, and prevention of overdue jobs. It is a portfolio project for a
Computer Engineering graduate seeking software engineering roles. It must be
production-style, not a CRUD demo.

## Stack (do not substitute without asking)
- Frontend: Next.js, React, TypeScript, Tailwind CSS, shadcn/ui
- Backend: Node.js, NestJS, REST + Socket.IO
- Data: PostgreSQL, Prisma
- Jobs: Redis, BullMQ
- Auth: Auth.js or equivalent, RBAC (admin, manager, technician, customer)
- Storage: S3 or Cloudflare R2
- Testing: Jest, Supertest, Playwright
- DevOps: Docker, GitHub Actions
- Monitoring: Sentry, OpenTelemetry

## Project files you can rely on
- 01-SPEC.md: what we are building and why
- ARCHITECTURE.md: decisions, schema, module layout (created in the planning chat)
- 02-SLICES.md: ordered build plan
- LEDGER.md: current state of the project (source of truth for "what exists")

If a file conflicts with something said earlier in a chat, the file wins.

## Working rules
1. I build chat-only: you send code, I paste it into my editor and run it.
   Give COMPLETE files with full paths. No "...rest unchanged" placeholders.
2. One slice per chat. Before writing code, list the files you will create or
   change, then wait for my "go".
3. Never trust a client-sent tenant_id. Tenant scope comes from the
   authenticated session and is enforced in a guard/Prisma layer.
4. Business logic (state machine, concurrency, SLA jobs, RBAC) ships with tests.
5. Explain each non-obvious design decision in 2-3 sentences. I must be able to
   defend it in an interview.
6. Be concise: no restating my request, no generic advice, no repeated
   summaries. Code first, short notes after.
7. If you are unsure about a library API or version, say so and tell me which
   doc page to check instead of guessing.
8. End every slice by outputting a LEDGER entry (format in LEDGER.md).

## Definition of done (whole project)
Deployed demo, seeded data, architecture diagram, README with design
decisions, tests green in CI, tenant-isolation tests, and resume bullets I can
honestly claim.
