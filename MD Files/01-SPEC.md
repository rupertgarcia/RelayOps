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
- A newly created work order has no prior version to check against — define
  explicitly what the version check does on create (e.g., always starts at
  1, no 409 possible on the create path itself).
- When a technician is reassigned off a job, their existing subscription to
  that job's detail room must be revoked immediately, not just blocked from
  re-subscribing going forward.

## Feature 2: Workflow state machine
States: SUBMITTED -> DIAGNOSIS -> AWAITING_APPROVAL -> IN_PROGRESS ->
QUALITY_CHECK -> COMPLETED (plus CANCELLED and DECLINED branches, to be
finalized in planning).
- Allowed transitions are defined in one table in code, enforced server-side
- Role-gated transitions (e.g., only the customer or manager can approve)
- Guard conditions (e.g., cannot COMPLETE unless QUALITY_CHECK passed)
- Every transition writes an audit-log row (who, from, to, when, reason)
- If SLA timers pause while awaiting customer approval, define the pause and
  resume logic together with any priority-driven deadline recalculation,
  precisely enough that the two can't drift out of sync with each other.
- The QC-recording step and the transition guard that depends on it (e.g.
  "cannot complete without passing QC") must reference the exact same field
  names and requirements — no mismatch between the endpoint contract and the
  guard condition.

## Feature 3: SLA monitoring (BullMQ)
- Each work order has a due time derived from tenant SLA settings
- Repeatable job scans for approaching and overdue jobs
- Approaching: notify assigned technician. Overdue/escalation: notify manager
- Every event recorded in audit history
- Idempotent notifications: dedupe key per (work order, event type, threshold)
  so retries never send duplicates; failed sends retry with backoff
- The duplicate-claim path must read work-order state inside the same
  transaction that claims the event — never act on state read before that
  transaction opened.
- Define validation bounds on SLA threshold settings (minimum/maximum
  minutes) so a misconfigured threshold can't silently produce wrong or
  missing notifications.
- Define precisely what a notification's "sent" status means: pushed to the
  socket, or confirmed received — the two have different failure handling.

## Feature 4: Analytics dashboard
Average completion time, jobs completed per technician, overdue percentage,
top repair categories, jobs awaiting approval, workload distribution.
All tenant-scoped.
- Each metric needs a written formula precise enough that two engineers
  would implement it identically (e.g., does completion time exclude paused
  SLA time? what's the exact window for "overdue percentage"?).

## Feature 5: Multi-tenancy and security
- Every tenant-owned table has `tenantId`; every query is tenant-scoped
- RBAC guards on endpoints and socket events
- Automated tests prove tenant A cannot read or mutate tenant B's data
  (REST and WebSocket)
- A suspended tenant's existing REST sessions and open sockets must be
  invalidated immediately — not just new logins blocked.
- Tenant scoping must explicitly state whether it covers nested
  include/relation filters, or whether each relation needs its own check.
- A device's ownership must be validated against the specific customer
  selected on the same work order — not assumed correct just because both
  share a tenantId.

## Feature 6: Customer portal and attachments
- Define the full customer-invitation lifecycle: how credentials are
  delivered, how identity is verified, how the portal account is activated,
  and what happens on an expired or reused invite.
- Define an explicit customer-facing data contract: which fields a customer
  must never receive (internal actor IDs, internal comments, internal audit
  metadata) on every endpoint and socket event they can reach — not just
  "some fields are internal."
- Device photo uploads to S3/R2 via presigned URLs: define accepted file
  types/sizes, how a presigned-but-never-confirmed upload is cleaned up, and
  how a confirmed upload is verified against what's actually in storage.

## Non-goals (to keep scope honest)
Payments, native mobile apps, inventory/parts purchasing, email-template
designer, billing.

## Resume claims I must be able to prove with the finished repo
- Multi-tenant platform with RBAC and tenant-isolation tests
- Real-time sync with optimistic concurrency control
- Workflow state machine with validated transitions and audit logging
- BullMQ SLA monitoring with idempotent retries
- E2E test coverage
