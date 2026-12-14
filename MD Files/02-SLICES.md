# RelayOps: Slice plan

Model guide (use what your plan offers):
- STRONG = the most capable model available to you. Use for design, concurrency, security, anything hard to fix later.
- LIGHT = a faster/cheaper model. Use for boilerplate, UI, config, docs.

Rule: one slice = one new chat. Start with the slice prompt from 04-PROMPTS.md.
Commit to Git when the slice's "Done when" is true, then update LEDGER.md.

---

## Slice P: Planning (no code)  [STRONG]
Output: ARCHITECTURE.md (module layout, Prisma schema, state machine table,
event list, endpoint list, tenant-scoping strategy, folder structure).
Done when: I have read and agree with ARCHITECTURE.md and saved it to the Project.

## Slice 0: Repo and infrastructure  [LIGHT]
- Monorepo layout (apps/api, apps/web, packages/shared)
- docker-compose: Postgres, Redis
- .env.example, scripts, lint/format config
- GitHub Actions: install, lint, test, build
Done when: `docker compose up` works, API and web both start, CI is green.

## Slice 1: Auth, tenants, RBAC  [STRONG]
- Tenant and User models, roles, sessions/JWT
- Guards that read tenant and role from the session
- Seed script: two tenants with users in every role
Done when: login works, guarded routes reject wrong roles, a Jest test shows
tenant A user cannot hit tenant B route, and a test shows a suspended
tenant's existing session is rejected on its next request.

## Slice 2: Schema and work-order CRUD  [STRONG for schema, LIGHT for CRUD]
- Prisma models: WorkOrder (with version, dueAt), Customer, Device, Comment,
  AuditLog, SlaSetting
- Tenant-scoped CRUD endpoints with DTO validation
Done when: CRUD works through Supertest, every query is tenant-scoped, pagination works.

## Slice 3: Workflow state machine and audit log  [STRONG]
- Transition table + service, guard conditions, role-gated transitions
- Audit row written in the same transaction as the transition
Done when: unit tests cover every valid and invalid transition, and a QC-bypass attempt fails.

## Slice 4: Optimistic concurrency and real-time  [STRONG]
- version check inside transactions, 409 on stale update
- Socket.IO gateway: auth on connect, tenant rooms, event broadcasting
- Test: two concurrent updates, exactly one wins
Done when: the concurrency test passes, a second browser sees updates live,
and a test shows a reassigned technician's existing socket subscription to
that job stops receiving further events.

## Slice 5: Frontend board and detail views  [LIGHT, STRONG for socket state sync]
- Auth pages, kanban-style board, job detail, comments, assignment UI
- Handle 409 by refetching and showing a conflict message
Done when: manager and technician accounts use the board live in two windows.

## Slice 6: SLA monitoring with BullMQ  [STRONG]
- Repeatable scan job, notification job, dedupe keys, backoff retries
- Audit entries for every SLA event
Done when: tests show a retried job produces exactly one notification, and a
test shows the event-claim transaction reads work-order state inside the
same transaction that claims it, not from an earlier read.

## Slice 7: Analytics dashboard  [LIGHT, STRONG for SQL aggregation review]
- Aggregation endpoints (tenant-scoped) and dashboard charts
Done when: all six metrics render from seeded data, match hand-checked
numbers, and each metric's formula is written down in LEDGER.md design
decisions.

## Slice 8: Customer portal and file uploads  [LIGHT]
- Customer sees only their jobs, approves or declines quotes
- Device photo uploads to S3/R2 via presigned URLs
Done when: a customer can submit, approve, and upload; cannot see others'
jobs; the invite -> activate -> login flow works end to end; uploads reject
wrong file types/oversized files; and an unconfirmed upload is cleaned up
after a defined TTL.

## Slice 9: Testing hardening  [STRONG for isolation tests, LIGHT for scaffolding]
- Tenant-isolation suite across REST and WebSocket
- Playwright E2E: submit -> diagnose -> approve -> repair -> QC -> complete
Done when: suite runs in CI and passes.

## Slice 10: Monitoring, deploy, docs  [LIGHT]
- Sentry, basic OpenTelemetry, deployment, seeded demo, README with
  architecture diagram and design-decision notes
Done when: a live demo link works and the README explains the hard parts.

## Final review chat  [STRONG]
Security, tenant leakage, concurrency edge cases, error handling. Produces a
fix list, not new features.

---
## If tokens run short, cut in this order (last = cut first)
Keep: Slices 0-4, 6, 9. Simplify: 7, 8, 10. Never cut: state machine,
concurrency, SLA idempotency, tenant tests. These are the resume claims.
