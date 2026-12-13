# RelayOps: Spec

One sentence: a real-time service operations platform that helps repair shops
and maintenance companies manage customer requests, assign technicians,
coordinate work, and prevent overdue jobs.

## Use case
A computer repair shop with five technicians. Customers submit requests; the
front desk records device + problem; a technician is assigned; the repair may
need diagnosis, customer approval, parts, and final testing. RelayOps replaces
spreadsheets, chat messages, and verbal updates. A manager sees what is
pending, who has it, what awaits customer approval, and what is near deadline.

## Roles
- Admin: manages the business (tenant) settings, users, SLA rules
- Manager: sees all jobs, reassigns, handles escalations, views analytics
- Technician: sees and updates assigned jobs
- Customer: submits requests, approves/declines quotes, sees own jobs only

## Feature 1: Real-time work-order board
- Socket.IO rooms per tenant (and per job for detail views)
- Synced events: status change, assignment, customer approval, comments,
  deadline notifications
- Conflict prevention: optimistic concurrency with a `version` integer on
  work orders; updates run in a DB transaction with
  `WHERE id = ? AND version = ?`; stale updates are rejected (HTTP 409) and the
  client refetches.

## Feature 2: Workflow state machine
States: SUBMITTED -> DIAGNOSIS -> AWAITING_APPROVAL -> IN_PROGRESS ->
QUALITY_CHECK -> COMPLETED (plus CANCELLED and DECLINED branches, to be
finalized in planning).
- Allowed transitions are defined in one table in code, enforced server-side
- Role-gated transitions (e.g., only the customer or manager can approve)
- Guard conditions (e.g., cannot COMPLETE unless QUALITY_CHECK passed)
- Every transition writes an audit-log row (who, from, to, when, reason)

## Feature 3: SLA monitoring (BullMQ)
- Each work order has a due time derived from tenant SLA settings
- Repeatable job scans for approaching and overdue jobs
- Approaching: notify assigned technician. Overdue/escalation: notify manager
- Every event recorded in audit history
- Idempotent notifications: dedupe key per (work order, event type, threshold)
  so retries never send duplicates; failed sends retry with backoff

## Feature 4: Analytics dashboard
Average completion time, jobs completed per technician, overdue percentage,
top repair categories, jobs awaiting approval, workload distribution.
All tenant-scoped.

## Feature 5: Multi-tenancy and security
- Every tenant-owned table has `tenantId`; every query is tenant-scoped
- RBAC guards on endpoints and socket events
- Automated tests prove tenant A cannot read or mutate tenant B's data
  (REST and WebSocket)

## Non-goals (to keep scope honest)
Payments, native mobile apps, inventory/parts purchasing, email-template
designer, billing.

## Resume claims I must be able to prove with the finished repo
- Multi-tenant platform with RBAC and tenant-isolation tests
- Real-time sync with optimistic concurrency control
- Workflow state machine with validated transitions and audit logging
- BullMQ SLA monitoring with idempotent retries
- E2E test coverage
