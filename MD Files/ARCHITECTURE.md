# RelayOps: ARCHITECTURE.md

Status: Draft v1 (Slice P). Source: 01-SPEC.md. Nothing is installed yet, so every
library API below is unverified against a real version (see A8). Read section 0 first.

---

## 0. Decisions for you, and assumptions

### 0.1 Decisions that are yours (recommendation first)

| ID | Decision | Recommendation | Cost if you choose otherwise |
|----|----------|----------------|------------------------------|
| D1 | Who owns auth | NestJS issues a 15-min access JWT and a rotating httpOnly refresh cookie; Next.js only consumes it. Why: REST and Socket.IO then verify with one verifier in one place. Auth.js JWT sessions are encrypted by default (check docs for your version), so Nest would have to decrypt them. | Slice 1 grows an adapter layer between Auth.js and Nest. |
| D2 | Login identity | `tenantSlug + email + password`; email unique per tenant, not globally. Same person can be a customer of two shops. | Global email means one tenant per person. |
| D3 | Front desk | Keep the 4 spec roles. Managers do intake. | Adding `FRONT_DESK` touches every role table below. |
| D4 | SLA clock in AWAITING_APPROVAL | Pause it (the shop is not the one waiting). Resume extends `dueAt`. | No pause = customers' slowness makes shops look overdue. |
| D5 | CANCELLED / DECLINED | Both terminal, no reopen and no clone in v1 — start a new work order manually if the job needs to be redone. | Reopen adds transitions out of terminal states and SLA restart rules. |
| D6 | Technician visibility | Only jobs assigned to them. | An unassigned "pool" view adds a scope rule and a claim transition. |
| D7 | Postgres RLS | Not in v1 core. Stretch goal in Slice 9 as second layer. | Doing it now slows Slices 1-4 (per-request transaction plumbing). |
| D8 | Composite tenant FKs | Yes: DB itself refuses cross-tenant references. Needs `prisma validate` (see 2.3). | Fallback: plain FKs plus service checks. |
| D9 | Notification channel | In-app only (stored row + socket). Email sits behind an interface, not built. | Email adds provider, templates, bounce handling. |
| D10 | Who records QC | Admin/Manager only in v1 (keeps self-QC out of the technician's own
hands — four-eyes principle). Technician four-eyes QC is a stretch goal. |
| D11 | Validation library | zod schemas in `packages/shared`, used by API (custom pipe) and web. | class-validator means DTOs duplicated in web. |

### 0.2 Assumptions (tell me if wrong)

| ID | Assumption |
|----|-----------|
| A1 | A user belongs to exactly one tenant. |
| A2 | SLA is wall-clock time. No business-hours calendar. |
| A3 | Money is integer cents, one currency per tenant, display only (payments are a non-goal). |
| A4 | A `Customer` can exist without a login. Portal accounts are created by invitation. |
| A5 | No hard deletes anywhere. Users are deactivated, work orders end in terminal states. Needed so audit rows never dangle. |
| A6 | REST lives under `/api/v1`. IDs are UUIDs. Offset pagination (`page`, `pageSize` max 100). |
| A7 | pnpm workspaces, no Turborepo. Playwright lives in a top-level `e2e/` workspace. |
| A8 | Library versions unverified. Flagged spots: Prisma 7 moved the datasource URL to `prisma.config.ts`; BullMQ job-scheduler API changed in v5; `findUnique` with extra non-unique filters needs a recent Prisma; BullMQ custom job IDs may reject `:`. Record real versions in LEDGER in Slice 0. |
| A9 | v1 runs API and BullMQ workers in one Nest process. Realtime publishing sits behind an interface so workers can split out later. |
| A10 | Changing a work order's priority recalculates `dueAt` from `createdAt` (Admin or Manager, same roles as `PATCH /work-orders/:id`). Editing SLA settings does not touch existing orders. |
| A11 | Customers see a filtered status timeline, never internal comments, internal audit actors, or SLA events. |

---

## 1. Folder structure

```
relayops/
├─ apps/
│  ├─ api/
│  │  ├─ prisma/
│  │  │  ├─ schema.prisma
│  │  │  ├─ migrations/            # incl. hand-written SQL: partial indexes, optional RLS
│  │  │  └─ seed.ts                # 2 tenants x 4 roles, categories, SLA settings, sample orders
│  │  ├─ src/
│  │  │  ├─ main.ts
│  │  │  ├─ app.module.ts
│  │  │  ├─ config/                # env validation
│  │  │  ├─ common/
│  │  │  │  ├─ tenant-context/     # AsyncLocalStorage: runInTenant(), runAsSystem(), current()
│  │  │  │  ├─ guards/             # JwtAuthGuard, RolesGuard
│  │  │  │  ├─ decorators/         # @Roles(), @CurrentUser()
│  │  │  │  ├─ filters/            # error -> { code, message } contract
│  │  │  │  └─ pipes/              # ZodValidationPipe
│  │  │  ├─ prisma/                # PrismaService + tenant-scoping extension
│  │  │  ├─ auth/                  # login, refresh, logout, token verifier (shared by REST + WS)
│  │  │  ├─ tenants/               # tenant settings, SLA settings
│  │  │  ├─ users/
│  │  │  ├─ customers/             # customers + devices
│  │  │  ├─ categories/
│  │  │  ├─ work-orders/           # CRUD, WorkOrderPolicy (role -> row scope), diagnosis, assign
│  │  │  ├─ workflow/              # transition service, guard conditions, uses shared table
│  │  │  ├─ comments/
│  │  │  ├─ audit/                 # append-only writer + history reader
│  │  │  ├─ realtime/              # Socket.IO gateway, auth middleware, RealtimePublisher
│  │  │  ├─ sla/                   # queues, dispatcher, scanner, event + deliver processors
│  │  │  ├─ notifications/
│  │  │  ├─ analytics/             # the only module allowed raw SQL
│  │  │  ├─ uploads/               # presigned URLs (S3/R2)
│  │  │  └─ health/
│  │  └─ test/
│  │     ├─ unit/ (colocated *.spec.ts also fine)
│  │     └─ e2e/                   # Supertest + socket.io-client suites, isolation suite
│  └─ web/
│     └─ src/
│        ├─ app/
│        │  ├─ (auth)/login
│        │  ├─ (staff)/board, work-orders/[id], analytics, settings
│        │  └─ (portal)/jobs, jobs/[id], jobs/new
│        ├─ components/            # shadcn/ui wrappers, board, job detail
│        ├─ lib/                   # api-client (handles 409), socket client, auth
│        └─ hooks/                 # useWorkOrderBoard, useWorkOrder (socket + refetch)
├─ packages/
│  └─ shared/
│     └─ src/
│        ├─ roles.ts               # Role const + helpers
│        ├─ workflow.ts            # status enum + the transition table (pure data)
│        ├─ events.ts              # socket event names + payload types
│        ├─ errors.ts              # error codes
│        └─ schemas/               # zod DTO schemas
├─ e2e/                            # Playwright (Slice 9)
├─ docker-compose.yml              # postgres, redis
├─ .github/workflows/ci.yml
├─ .env.example
└─ pnpm-workspace.yaml
```

Why the transition table is in `shared`: the API enforces it; the web reads the same data to
show only legal buttons. One definition, but only the server is trusted.

---

## 2. Prisma schema

### 2.1 tenantId strategy

| Rule | Detail |
|------|--------|
| Every table except `Tenant` has `tenantId` | Non-null, indexed first in every composite index. |
| Required relations use composite FKs `(tenantId, id)` | A row in tenant A physically cannot reference a row in tenant B. Each referenced model has `@@unique([tenantId, id])`. |
| Optional relations (assignee, actor, portal user) use plain FKs | Composite optional FKs fight Prisma (disconnect tries to null `tenantId`). Service-level check and a test cover them. |
| `version Int` on `WorkOrder` | Incremented on every mutation. Separate from `updatedAt`. |
| Partial index for the SLA scan | Prisma cannot express it; hand-written migration (2.4). |

### 2.2 Schema

```prisma
generator client {
  provider = "prisma-client-js"
}

datasource db {
  provider = "postgresql"
  url      = env("DATABASE_URL")
}

enum Role {
  ADMIN
  MANAGER
  TECHNICIAN
  CUSTOMER
}

enum TenantStatus {
  ACTIVE
  SUSPENDED
}

enum WorkOrderStatus {
  SUBMITTED
  DIAGNOSIS
  AWAITING_APPROVAL
  IN_PROGRESS
  QUALITY_CHECK
  COMPLETED
  CANCELLED
  DECLINED
}

enum Priority {
  LOW
  NORMAL
  HIGH
  URGENT
}

enum CommentVisibility {
  INTERNAL
  CUSTOMER
}

enum AuditAction {
  WORK_ORDER_CREATED
  STATUS_CHANGED
  ASSIGNED
  UPDATED
  DIAGNOSIS_SAVED
  QC_RECORDED
  COMMENT_ADDED
  SLA_APPROACHING
  SLA_OVERDUE
  SLA_ESCALATED
  SLA_NOTIFICATION_FAILED
}

enum NotificationType {
  SLA_APPROACHING
  SLA_OVERDUE
  SLA_ESCALATED
}

enum NotificationStatus {
  PENDING
  SENT
  FAILED
}

model Tenant {
  id        String       @id @default(uuid()) @db.Uuid
  slug      String       @unique
  name      String
  status    TenantStatus @default(ACTIVE)
  timezone  String       @default("UTC")
  createdAt DateTime     @default(now())

  users           User[]
  refreshSessions RefreshSession[]
  customers       Customer[]
  devices         Device[]
  categories      RepairCategory[]
  workOrders      WorkOrder[]
  comments        Comment[]
  attachments     Attachment[]
  auditLogs       AuditLog[]
  notifications   Notification[]
  slaSettings     SlaSetting[]
  counter         TenantCounter?
}

model TenantCounter {
  tenantId            String @id @db.Uuid
  nextWorkOrderNumber Int    @default(1)

  tenant Tenant @relation(fields: [tenantId], references: [id])
}

model User {
  id           String   @id @default(uuid()) @db.Uuid
  tenantId     String   @db.Uuid
  email        String
  name         String
  passwordHash String
  role         Role
  isActive     Boolean  @default(true)
  createdAt    DateTime @default(now())

  tenant          Tenant           @relation(fields: [tenantId], references: [id])
  refreshSessions RefreshSession[]
  customerProfile Customer?
  createdOrders   WorkOrder[]      @relation("WorkOrderCreator")
  assignedOrders  WorkOrder[]      @relation("WorkOrderAssignee")
  comments        Comment[]
  attachments     Attachment[]
  auditActions    AuditLog[]
  notifications   Notification[]

  @@unique([tenantId, id])
  @@unique([tenantId, email])
  @@index([tenantId, role])
}

model RefreshSession {
  id        String    @id @default(uuid()) @db.Uuid
  tenantId  String    @db.Uuid
  userId    String    @db.Uuid
  tokenHash String    @unique
  expiresAt DateTime
  revokedAt DateTime?
  userAgent String?
  createdAt DateTime  @default(now())

  tenant Tenant @relation(fields: [tenantId], references: [id])
  user   User   @relation(fields: [tenantId, userId], references: [tenantId, id])

  @@index([tenantId, userId])
  @@index([expiresAt])
}

model Customer {
  id        String   @id @default(uuid()) @db.Uuid
  tenantId  String   @db.Uuid
  userId    String?  @unique @db.Uuid
  name      String
  email     String?
  phone     String?
  createdAt DateTime @default(now())

  tenant     Tenant      @relation(fields: [tenantId], references: [id])
  user       User?       @relation(fields: [userId], references: [id])
  devices    Device[]
  workOrders WorkOrder[]

  @@unique([tenantId, id])
  @@index([tenantId, email])
  @@index([tenantId, name])
}

model Device {
  id           String   @id @default(uuid()) @db.Uuid
  tenantId     String   @db.Uuid
  customerId   String   @db.Uuid
  type         String
  brand        String?
  model        String?
  serialNumber String?
  createdAt    DateTime @default(now())

  tenant     Tenant      @relation(fields: [tenantId], references: [id])
  customer   Customer    @relation(fields: [tenantId, customerId], references: [tenantId, id])
  workOrders WorkOrder[]

  @@unique([tenantId, id])
  @@index([tenantId, customerId])
}

model RepairCategory {
  id        String   @id @default(uuid()) @db.Uuid
  tenantId  String   @db.Uuid
  name      String
  createdAt DateTime @default(now())

  tenant     Tenant      @relation(fields: [tenantId], references: [id])
  workOrders WorkOrder[]

  @@unique([tenantId, id])
  @@unique([tenantId, name])
}

model SlaSetting {
  id                  String   @id @default(uuid()) @db.Uuid
  tenantId            String   @db.Uuid
  priority            Priority
  targetMinutes       Int
  warnBeforeMinutes   Int
  escalateAfterMinutes Int

  tenant Tenant @relation(fields: [tenantId], references: [id])

  @@unique([tenantId, priority])
}

model WorkOrder {
  id               String          @id @default(uuid()) @db.Uuid
  tenantId         String          @db.Uuid
  number           Int
  customerId       String          @db.Uuid
  deviceId         String          @db.Uuid
  categoryId       String          @db.Uuid
  createdById      String          @db.Uuid
  assigneeId       String?         @db.Uuid
  title            String
  description      String
  status           WorkOrderStatus @default(SUBMITTED)
  priority         Priority        @default(NORMAL)
  diagnosisNote    String?
  quoteAmountCents Int?
  quoteNote        String?
  approvedAt       DateTime?
  qcPassedAt       DateTime?
  dueAt            DateTime
  slaPausedAt      DateTime?
  slaPausedTotalSec Int            @default(0)
  completedAt      DateTime?
  closedAt         DateTime?
  version          Int             @default(1)
  createdAt        DateTime        @default(now())
  updatedAt        DateTime        @updatedAt

  tenant    Tenant         @relation(fields: [tenantId], references: [id])
  customer  Customer       @relation(fields: [tenantId, customerId], references: [tenantId, id])
  device    Device         @relation(fields: [tenantId, deviceId], references: [tenantId, id])
  category  RepairCategory @relation(fields: [tenantId, categoryId], references: [tenantId, id])
  createdBy User           @relation("WorkOrderCreator", fields: [tenantId, createdById], references: [tenantId, id])
  assignee  User?          @relation("WorkOrderAssignee", fields: [assigneeId], references: [id])

  comments      Comment[]
  attachments   Attachment[]
  auditLogs     AuditLog[]
  notifications Notification[]

  @@unique([tenantId, id])
  @@unique([tenantId, number])
  @@index([tenantId, status])
  @@index([tenantId, assigneeId, status])
  @@index([tenantId, customerId])
  @@index([tenantId, categoryId])
  @@index([tenantId, createdAt])
  @@index([tenantId, completedAt])
}

model Comment {
  id          String            @id @default(uuid()) @db.Uuid
  tenantId    String            @db.Uuid
  workOrderId String            @db.Uuid
  authorId    String            @db.Uuid
  body        String
  visibility  CommentVisibility @default(INTERNAL)
  createdAt   DateTime          @default(now())

  tenant    Tenant    @relation(fields: [tenantId], references: [id])
  workOrder WorkOrder @relation(fields: [tenantId, workOrderId], references: [tenantId, id])
  author    User      @relation(fields: [tenantId, authorId], references: [tenantId, id])

  @@index([tenantId, workOrderId, createdAt])
}

model Attachment {
  id           String    @id @default(uuid()) @db.Uuid
  tenantId     String    @db.Uuid
  workOrderId  String    @db.Uuid
  uploadedById String    @db.Uuid
  storageKey   String    @unique
  contentType  String
  sizeBytes    Int
  confirmedAt  DateTime?
  createdAt    DateTime  @default(now())

  tenant     Tenant    @relation(fields: [tenantId], references: [id])
  workOrder  WorkOrder @relation(fields: [tenantId, workOrderId], references: [tenantId, id])
  uploadedBy User      @relation(fields: [tenantId, uploadedById], references: [tenantId, id])

  @@index([tenantId, workOrderId])
}

model AuditLog {
  id           String           @id @default(uuid()) @db.Uuid
  tenantId     String           @db.Uuid
  workOrderId  String           @db.Uuid
  action       AuditAction
  actorId      String?          @db.Uuid
  actorRole    Role?
  fromStatus   WorkOrderStatus?
  toStatus     WorkOrderStatus?
  reason       String?
  metadata     Json?
  versionAfter Int?
  dedupeKey    String?
  createdAt    DateTime         @default(now())

  tenant    Tenant    @relation(fields: [tenantId], references: [id])
  workOrder WorkOrder @relation(fields: [tenantId, workOrderId], references: [tenantId, id])
  actor     User?     @relation(fields: [actorId], references: [id])

  @@unique([tenantId, dedupeKey])
  @@index([tenantId, workOrderId, createdAt])
  @@index([tenantId, createdAt])
}

model Notification {
  id          String             @id @default(uuid()) @db.Uuid
  tenantId    String             @db.Uuid
  workOrderId String             @db.Uuid
  recipientId String             @db.Uuid
  type        NotificationType
  dedupeKey   String
  status      NotificationStatus @default(PENDING)
  attempts    Int                @default(0)
  payload     Json?
  sentAt      DateTime?
  readAt      DateTime?
  createdAt   DateTime           @default(now())

  tenant    Tenant    @relation(fields: [tenantId], references: [id])
  workOrder WorkOrder @relation(fields: [tenantId, workOrderId], references: [tenantId, id])
  recipient User      @relation(fields: [tenantId, recipientId], references: [tenantId, id])

  @@unique([tenantId, dedupeKey])
  @@index([tenantId, recipientId, readAt])
}
```

### 2.3 Schema notes

| Topic | Note |
|-------|------|
| Validation status | Section 2.2 passes Prisma's schema validator (Prisma 6.19 parser; a deliberately broken control schema was correctly rejected). This checks syntax, relations and the composite FKs. It does **not** check migrations or a live database, because the engine binaries could not be downloaded in the planning sandbox. Re-run `prisma validate` and `prisma migrate dev` in Slice 0. Prisma 7 changes the datasource block (A8). |
| `number` | Human-readable per-tenant order number. Allocated by atomic `UPDATE "TenantCounter" ... RETURNING` inside the create transaction. Why: `max()+1` races; a counter row only contends within one tenant on create. |
| `AuditLog.dedupeKey` | Null for normal rows (Postgres allows many NULLs under a unique index). SLA event rows set it, so the audit row is the idempotency claim (section 7). |
| `Notification` | One row per recipient. `dedupeKey` = event key + recipient id. |
| Quote fields | Live on `WorkOrder`, frozen once status leaves DIAGNOSIS. No quote history in v1. |
| Append-only audit | No update/delete code path. Optional hardening: revoke UPDATE/DELETE on `AuditLog` for the app DB role. |
| Storage keys | `{tenantId}/{workOrderId}/{uuid}`, so a bucket policy or listing bug still sees tenant boundaries. |
| Categories | Table, not enum, so analytics groups are stable and shops can customise. Seed includes "Other". |

### 2.4 Hand-written migration SQL (not expressible in Prisma)

| Purpose | SQL idea |
|---------|----------|
| SLA scan | Partial index on `("tenantId", "dueAt")` `WHERE status NOT IN ('COMPLETED','CANCELLED','DECLINED') AND "slaPausedAt" IS NULL` |
| Sanity | `CHECK ("version" >= 1)`, `CHECK ("quoteAmountCents" >= 0)` |
| Optional (D7) | RLS policies on every tenant table, `FORCE ROW LEVEL SECURITY`, non-owner app role |

---

## 3. Workflow state machine

### 3.1 Transition table (the single source of truth)

All transitions also require: tenant match, row in the actor's scope (3.4), `expectedVersion` match, current status equals `From`.

| # | From | To | Who may trigger | Guard conditions | Required input | Side effects |
|---|------|----|-----------------|------------------|----------------|--------------|
| T1 | SUBMITTED | DIAGNOSIS | Admin, Manager, assigned Technician | `assigneeId` is set | none | none |
| T2 | DIAGNOSIS | AWAITING_APPROVAL | Admin, Manager, assigned Technician | `diagnosisNote` and `quoteAmountCents` present | none | `slaPausedAt = now` |
| T3 | AWAITING_APPROVAL | IN_PROGRESS | Customer (own order); Admin, Manager on behalf | quote present; assignee still active | on-behalf needs `reason` (e.g. "approved by phone") | `approvedAt = now`; resume clock: `dueAt += now - slaPausedAt`, add to `slaPausedTotalSec`, clear `slaPausedAt` |
| T4 | AWAITING_APPROVAL | DECLINED | Customer (own order); Admin, Manager on behalf | none | on-behalf needs `reason` | `closedAt = now`; clear `slaPausedAt` |
| T5 | AWAITING_APPROVAL | DIAGNOSIS | Admin, Manager, assigned Technician | none | `reason` (quote revision) | resume clock as in T3; clear quote freeze |
| T6 | IN_PROGRESS | QUALITY_CHECK | Admin, Manager, assigned Technician | none | none | `qcPassedAt = null` |
| T7 | QUALITY_CHECK | IN_PROGRESS | Admin, Manager | none | `reason` (QC notes) | `qcPassedAt = null` |
| T8 | QUALITY_CHECK | COMPLETED | Admin, Manager, assigned Technician | `qcPassedAt IS NOT NULL` | none | `completedAt = closedAt = now` |
| T9 | any non-terminal | CANCELLED | Admin, Manager; Customer only from SUBMITTED (own order) | none | `reason` (mandatory) | `closedAt = now`; clear `slaPausedAt` |

Not transitions (but versioned and audited): assignment changes, diagnosis/quote edits, QC pass record, priority/edit changes.

Only T3 re-checks assignee activity, since it's the one transition that commits the shop to
paid work; other transitions rely on `JwtAuthGuard`'s per-request user reload to block the
inactive user's *own* requests, not requests made on their behalf.

### 3.2 Audit fields (one row per state change, same transaction)

`tenantId, workOrderId, action=STATUS_CHANGED, fromStatus, toStatus, actorId, actorRole, reason, metadata{via: STAFF|PORTAL|ON_BEHALF}, versionAfter, createdAt`

### 3.3 CANCELLED / DECLINED handling (decision D5)

| | DECLINED | CANCELLED |
|---|----------|-----------|
| Meaning | Customer saw the quote and said no | Job stopped for any other reason |
| Allowed from | AWAITING_APPROVAL only | SUBMITTED, DIAGNOSIS, AWAITING_APPROVAL, IN_PROGRESS, QUALITY_CHECK |
| Who | Customer, or staff on behalf | Staff any time; customer only before work starts (SUBMITTED) |
| Reason | Optional (required when staff acts on behalf) | Required |
| Terminal | Yes | Yes |
| SLA | Clock stops, no more SLA events | Clock stops, no more SLA events |
| Analytics | Counted separately from cancelled | Counted separately from declined |
| After terminal | Edits, assignment, transitions rejected (`422 WORK_ORDER_CLOSED`). Staff may still add comments (pickup notes). | Same |

Why two states: "customer refused the quote" and "we or the customer withdrew" are different business signals, and conflating them ruins the approval-rate analytics.

### 3.4 Write path for version-bumping WorkOrder mutations

| Step | What happens |
|------|--------------|
| 1 | Load order with the actor's scope fragment (`WorkOrderPolicy`). Not found or out of scope = `404`. |
| 2 | Fast-fail: `body.version !== order.version` = `409 STALE_VERSION` (cheap, avoids work). |
| 3 | Role check and transition guard conditions (`403 FORBIDDEN_TRANSITION`, `422 INVALID_TRANSITION`, `422 GUARD_FAILED`). |
| 4 | One DB transaction: `updateMany WHERE id, tenantId, version` with `version: {increment: 1}`; if `count !== 1` throw `409`. Then insert audit row. |
| 5 | After commit only: publish domain events to `RealtimePublisher`. |

Why this is safe at the default READ COMMITTED level: when two requests race, the second `UPDATE` waits for the first's row lock, re-evaluates `WHERE version = ?` against the committed row, and matches zero rows. Exactly one wins, no explicit row locks held across requests.

Comments, attachments and notifications do not bump `WorkOrder.version` (chat must not cause 409s on the board).

### 3.5 Error contract

| HTTP | Code | When |
|------|------|------|
| 401 | UNAUTHENTICATED | Missing/invalid/expired token |
| 403 | FORBIDDEN / FORBIDDEN_TRANSITION | Role cannot use the endpoint / role cannot make this transition |
| 404 | NOT_FOUND | Missing, other tenant, or outside the actor's scope (same answer, no enumeration) |
| 409 | STALE_VERSION (+ `currentVersion`) | Optimistic lock failure |
| 422 | INVALID_TRANSITION, GUARD_FAILED, WORK_ORDER_CLOSED | State rules |
| 429 | RATE_LIMITED | Throttled (login especially) |

---

## 4. Tenant-scoping strategy

### 4.1 Where tenantId comes from, and how it is enforced

| Entry point | Source of tenantId | Enforcement |
|-------------|--------------------|-------------|
| REST | Signed access-token claim, verified by `JwtAuthGuard`. Never from body, query, or params. | Guard sets `TenantContext` (AsyncLocalStorage). Prisma extension reads it. DTO schemas are strict, so a stray `tenantId` field is rejected. Guard also loads the user row each request (PK lookup), so deactivation or role change applies immediately. |
| Socket.IO | `handshake.auth.token`, verified in connection middleware, stored in `socket.data`. | Server computes room names from `socket.data`; client never sends a tenant or room name. Every handler is explicitly wrapped in `runInTenant(...)`. Token expiry disconnects the socket. |
| BullMQ | `tenantId` in the job payload, produced only by server code (dispatcher, scanner). | Processor checks tenant exists and is ACTIVE, then runs inside `runInTenant`. |
| Pre-auth (login, refresh, dispatcher listing tenants) | Tenant slug from login body; refresh-token hash lookup; tenant list. | These few lookups use `runAsSystem()`, allowed only in `AuthService` and the SLA dispatcher. Greppable and reviewed. |

### 4.2 Options considered

| Option | Isolation | Cost / risk | Verdict |
|--------|-----------|-------------|---------|
| A. Database or schema per tenant | Strongest | N migrations, per-tenant connections, awkward with Prisma, overkill for 5-tech shops | Rejected |
| B. Shared schema + Prisma client extension + AsyncLocalStorage | Good, app-enforced | One missed raw query leaks; mitigated below | **Chosen** |
| C. Shared schema + Postgres RLS | Enforced even against app bugs | Needs per-transaction `SET LOCAL`, non-owner DB role, more Prisma plumbing; harder debugging | Stretch (D7) |
| D. Manual `where: { tenantId }` in every query | None beyond discipline | One forgotten filter = breach | Rejected |

### 4.3 Defense layers

| Layer | What it does |
|-------|--------------|
| 1. Prisma extension | Injects `tenantId` into `where` for find/update/delete/count/aggregate/groupBy; sets it on `create`/`createMany`; **throws if no tenant context** (fail closed). Rejects a caller-supplied different `tenantId`. |
| 2. Composite FKs | Cross-tenant references fail at the database. |
| 3. Raw SQL ban | `$queryRaw` / `$executeRaw` allowed only in `analytics/` through a helper that requires `tenantId`; a lint rule or CI grep fails elsewhere. The extension cannot see raw SQL, so this is the biggest hole to watch. |
| 4. Row policy | `WorkOrderPolicy.scope(user)`: Admin/Manager `{}`; Technician `{ assigneeId: user.id }`; Customer `{ customer: { userId: user.id } }`. Applied to list, get, history, comments, uploads, and socket subscribe. |
| 5. Tests | Slice 1: route-level cross-tenant test. Slice 9: generated matrix that walks every REST route with tenant B's token against tenant A ids, plus socket and job suites. |
| 6. RLS (D7) | Optional second wall. |

Optional-FK gap: `assigneeId`, `actorId`, `Customer.userId` are plain FKs, so the service must verify the target user belongs to the same tenant. One explicit test each.

---

## 5. Endpoints

Roles: **A** Admin, **M** Manager, **T** Technician, **C** Customer. `T*` = assigned jobs only. `C*` = own jobs only. All mutating work-order calls take `version` in the body. Prefix `/api/v1`.

### Auth and config

| Method | Path | Roles | Notes |
|--------|------|-------|-------|
| POST | /auth/login | public | `{tenantSlug, email, password}`, throttled |
| POST | /auth/refresh | public (cookie) | Rotates refresh token |
| POST | /auth/logout | any | Revokes session |
| GET | /auth/me | any | |
| GET | /tenant | A, M | |
| PATCH | /tenant | A | Name, timezone |
| GET | /sla-settings | A, M | |
| PUT | /sla-settings/:priority | A | Target, warn-before, escalate-after |
| GET | /categories | A, M, T, C | |
| POST, PATCH | /categories, /categories/:id | A, M | |
| GET | /users | A, M | |
| POST | /users | A | Create staff |
| PATCH | /users/:id | A | Role, name, active (no delete) |

### Customers and devices

| Method | Path | Roles | Notes |
|--------|------|-------|-------|
| GET, POST | /customers | A, M | |
| GET, PATCH | /customers/:id | A, M | |
| POST | /customers/:id/portal-invite | A, M | Creates CUSTOMER user (Slice 8) |
| GET, POST | /customers/:id/devices | A, M, C* | C only for own record |
| PATCH | /devices/:id | A, M | |

### Work orders

| Method | Path | Roles | Notes |
|--------|------|-------|-------|
| GET | /work-orders | A, M, T*, C* | Filters: status, assigneeId, priority, overdue, q; paged |
| POST | /work-orders | A, M, C | Customer: identity from session, priority forced NORMAL |
| GET | /work-orders/:id | A, M, T*, C* | |
| PATCH | /work-orders/:id | A, M | title, description, priority, category. **`status` is not writable here** |
| POST | /work-orders/:id/assign | A, M | `assigneeId` must be an active technician in the tenant |
| PUT | /work-orders/:id/diagnosis | A, M, T* | Diagnosis note + quote; only in DIAGNOSIS |
| POST | /work-orders/:id/transitions | per table 3.1 | `{to, reason?, version}` |
| POST | /work-orders/:id/qc | A, M | `{passed, notes, version}`; pass sets `qcPassedAt`; fail runs T7 |
| GET | /work-orders/:id/history | A, M, T*, C* | Customer gets filtered status timeline (A11) |
| GET, POST | /work-orders/:id/comments | A, M, T*, C* | Customer sees and posts only `CUSTOMER` visibility |

### Attachments, notifications, analytics

| Method | Path | Roles | Notes |
|--------|------|-------|-------|
| POST | /work-orders/:id/attachments/presign | A, M, T*, C* | Creates unconfirmed row, returns upload URL |
| POST | /work-orders/:id/attachments/:attId/confirm | same | Marks `confirmedAt` |
| GET | /work-orders/:id/attachments | same | |
| GET | /attachments/:id/download-url | same | Short-lived signed URL |
| GET | /notifications | A, M, T | Own only |
| POST | /notifications/:id/read, /notifications/read-all | A, M, T | Own only |
| GET | /analytics/completion-time | A, M | Avg of `completedAt - createdAt - slaPausedTotalSec` |
| GET | /analytics/throughput-by-technician | A, M | Completed per technician |
| GET | /analytics/overdue-rate | A, M | Share completed late or currently overdue |
| GET | /analytics/top-categories | A, M | |
| GET | /analytics/awaiting-approval | A, M | Count and oldest wait |
| GET | /analytics/workload | A, M | Open jobs per technician by status |
| GET | /health | public | |

All analytics take `from`, `to`. Raw SQL allowed here only, tenant id passed by the helper.

---

## 6. Socket.IO design

Namespace `/realtime`. Server-to-client broadcast plus subscribe/unsubscribe only. **All mutations go through REST.** Why: one validated path for RBAC, versioning, and tests, and `409` semantics stay simple. Spec's "RBAC on socket events" is satisfied by guarding connect and subscribe.

### Rooms

| Room | Who joins | Carries |
|------|-----------|---------|
| `t:{tenantId}:staff` | Admin, Manager on connect (server-decided) | Board events for every order |
| `u:{tenantId}:{userId}` | Every user on connect | Their assignments, their own orders (customer), their notifications |
| `wo:{tenantId}:{woId}:staff` | A, M, T* after `wo.subscribe` + policy check | Detail-view events incl. internal comments |
| `wo:{tenantId}:{woId}:cust` | C* after `wo.subscribe` + policy check | Detail-view events, customer-visible only |

Tenant id is part of every room name and clients never name rooms, so cross-tenant joins are structurally impossible.

### Events

| Event | Direction | Payload | Room(s) |
|-------|-----------|---------|---------|
| `wo.subscribe` | C to S | `{workOrderId}` (ack `{ok}` or error) | n/a |
| `wo.unsubscribe` | C to S | `{workOrderId}` | n/a |
| `workorder.created` | S to C | `{id, number, status, priority, assigneeId, dueAt, version}` | staff; creator/customer `u:` |
| `workorder.updated` | S to C | `{id, version, patch}` | staff; assignee `u:`; customer `u:`; `wo:*` |
| `workorder.status_changed` | S to C | `{id, from, to, version, reason?}` | same as above |
| `workorder.assigned` | S to C | `{id, fromAssigneeId, toAssigneeId, version}` | staff; old and new assignee `u:`; `wo:*` |
| `workorder.quote_decided` | S to C | `{id, decision: APPROVED\|DECLINED, via, version}` | staff; assignee `u:`; `wo:*` |
| `comment.created` | S to C | `{id, workOrderId, authorId, visibility, body, createdAt}` | INTERNAL: `wo:*:staff` only. CUSTOMER: both `wo:*` rooms |
| `notification.created` | S to C | `{id, type, workOrderId, createdAt}` | recipient `u:` |

Rules:

| Rule | Why |
|------|-----|
| Payloads carry `version`; the client applies an event only if `version === local + 1`, else refetches. | Detects missed or reordered events without sequence tracking. |
| Events are emitted after DB commit, never inside the transaction. | A rollback must not leave phantom events. |
| On reconnect the client refetches the board. | Events during disconnect are not replayed (no outbox in v1). |
| Server disconnects when the access token expires; client reconnects with a fresh token. | Bounds role staleness to 15 min. |
| Redis adapter (`@socket.io/redis-adapter`) from day one. | Lets the API scale past one instance without redesign. |
| `reason` text must assume a customer may read it. | `status_changed` reaches customer rooms with no redaction step before publish. |

---

## 7. BullMQ design

Redis needs `maxRetriesPerRequest: null` and a `noeviction` policy for BullMQ (check docs for your version). Use `_` in custom job IDs, not `:` (A8).

### Queues and jobs

| Queue / Job | Trigger | Payload | Idempotency key | Retries |
|-------------|---------|---------|-----------------|---------|
| `sla` / `dispatch` | Repeatable, every 60 s (job scheduler API; check version) | none | scheduler id `sla-dispatch` | 1 |
| `sla` / `scan` | One per ACTIVE tenant, from dispatch | `{tenantId}` | jobId `scan_{tenantId}_{minuteBucket}` | 3, backoff 5 s |
| `sla` / `event` | Scanner, per order crossing a threshold | `{tenantId, workOrderId, type, dueAtEpochSec}` | jobId = **event key** (below); DB claim is the real guard | 5, exponential from 5 s |
| `notifications` / `deliver` | `event` job, per notification row | `{tenantId, notificationId}` | jobId `deliver_{notificationId}`; DB status compare-and-set | 5, exponential from 5 s |

### Thresholds (per tenant and priority, from `SlaSetting`)

| Type | Fires when | Recipients |
|------|-----------|------------|
| SLA_APPROACHING | `dueAt - warnBeforeMinutes <= now < dueAt` | Assigned technician |
| SLA_OVERDUE | `now >= dueAt` | All active managers |
| SLA_ESCALATED | `now >= dueAt + escalateAfterMinutes` | All active managers and admins |

Scan runs one Prisma query per priority (4 per tenant) over open, unpaused orders. That avoids raw SQL and uses the partial index from 2.4. Worst-case lag is about one scan interval.

### Idempotency design

Event key = `sla_{workOrderId}_{type}_{dueAtEpochSec}`. It includes `dueAt` so a legitimately moved deadline (clock resume, priority change) re-arms the warning, while retries of the same deadline never duplicate.

| Step | What happens | Why duplicates are impossible |
|------|--------------|-------------------------------|
| 1 `event` job transaction | Re-read order; abort if closed, paused, or `dueAt` changed. Insert `AuditLog` with `dedupeKey = event key`. On unique violation: already claimed, skip to step 3. Then `createMany skipDuplicates` notification rows keyed `{event key}_{recipientId}`. | Unique `(tenantId, dedupeKey)` makes the claim atomic. The audit row and the notifications commit or roll back together. |
| 2 | Enqueue one `deliver` job per new notification. | BullMQ jobId is a convenience only; once a finished job is removed the id can be reused, so the database is the source of truth. |
| 3 `deliver` job | `UPDATE Notification SET status=SENT WHERE id AND status <> SENT` after pushing to socket; retries re-run only this step. | Retries re-deliver at most the same row; the client dedupes by notification id. |
| Final failure | Status `FAILED`, `attempts` recorded, audit `SLA_NOTIFICATION_FAILED`, Sentry event. | Failures stay visible; not silently retried forever. |

Honest limit: delivery is at-least-once (a crash between socket push and the status update can resend). Creation is exactly-once. The Slice 6 test asserts exactly one `Notification` row and one audit row after forced retries.

Workers wrap each job in `runInTenant(payload.tenantId)`, so the same extension that guards REST guards jobs.

---

## 8. Top 9 risks

| # | Risk | How the design addresses it | Proven by |
|---|------|-----------------------------|-----------|
| 1 | Cross-tenant data leak (missed filter, raw SQL) | Fail-closed Prisma extension, composite FKs, raw-SQL ban outside analytics, optional RLS | Slice 1 route test; Slice 9 generated REST/WS/job matrix |
| 2 | Lost update on concurrent edits | `version` + `UPDATE ... WHERE version` inside a transaction, 409 + refetch | Slice 4: two parallel updates, exactly one wins |
| 3 | State machine bypass (generic PATCH of status, QC skip) | `status` not writable via PATCH; one `WorkflowService`; `qcPassedAt` guard on T8; transition table in one place | Slice 3: test every from/to pair (8x8) plus QC-bypass |
| 4 | Duplicate or missed SLA notifications | DB unique claim on event key, `dueAt` in key, backoff retries, partial index, per-tenant fan-out | Slice 6: forced retry yields one notification |
| 5 | Socket leakage (wrong room, internal comments to customers, stale token) | Server-chosen rooms with tenant in the name, subscribe authorized by `WorkOrderPolicy`, staff/customer room split, no actor identifiers in customer-reachable payloads, disconnect on token expiry | Slice 9: socket.io-client tests per role |
| 6 | In-tenant IDOR and stale privileges (technician sees others' jobs, customer sees others') | Policy scope in every query, 404 for out-of-scope, user row loaded per request | Slice 2/9: role-by-route matrix |
| 7 | Audit gaps or tampering | Audit row written in the same transaction as the change, append-only code path, optional DB revoke | Slice 3: rollback test shows no orphan state or audit row |
| 8 | Realtime and DB drift (lost or out-of-order events) | Emit after commit, version-gap detection, refetch on reconnect; outbox deliberately deferred | Slice 5: simulated dropped event triggers refetch |
| 9 | Attachment leakage or orphaned uploads (wrong tenant's bucket path, unconfirmed uploads piling up) | Storage key embeds `{tenantId}/{workOrderId}/{uuid}`, presign/confirm two-step, `WorkOrderPolicy` scope applied to attachment routes | Slice 7: presign/confirm flow, bucket-policy check, storage-key tenant isolation test (upload as tenant A, attempt fetch as tenant B → 404) |

Deferred on purpose (say so in the README): outbox pattern, business-hours SLA, multi-instance worker split, email delivery, quote history.

## Amendments v1.1
- D1-D9, D11 accepted as recommended. D10 changed (see 0.1).
- Slice 0: pin Prisma to 6.x (schema uses datasource url = env(...)); record
  real versions in LEDGER.
- Slice 1: CORS allowlist; CSRF protection for the refresh cookie
  (SameSite + Origin check).
- Slice 6: scanner skips orders whose event key already has an AuditLog
  claim, so overdue orders are not re-enqueued every minute.
- Tenant extension does not cover nested include/relation filters. Add a test
  per optional FK (assignee, actor, Customer.userId) for same-tenant checks.