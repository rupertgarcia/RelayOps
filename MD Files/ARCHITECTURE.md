# RelayOps: ARCHITECTURE.md

Status: Draft v1.2 (Slice P, after gap-fill). Source: 01-SPEC.md, 00-PROJECT-INSTRUCTIONS.md, 02-SLICES.md.
Nothing is installed yet, so every library API below is unverified against a real version (see A8).
Read section 0 first. Sections 1-8 are the original design with v1.2 corrections applied in place;
section 9 holds the gap-fill specifications (one subsection per spec requirement, 9.1-9.18).

---

## 0. Decisions for you, and assumptions

### 0.1 Decisions that are yours (recommendation first)

| ID | Decision | Recommendation | Cost if you choose otherwise |
|----|----------|----------------|------------------------------|
| D1 | Who owns auth | NestJS issues a 15-min access JWT and a rotating httpOnly refresh cookie; Next.js only consumes it. Why: REST and Socket.IO then verify with one verifier in one place. Auth.js JWT sessions are encrypted by default (check docs for your version), so Nest would have to decrypt them. | Slice 1 grows an adapter layer between Auth.js and Nest. |
| D2 | Login identity | `tenantSlug + email + password`; email unique per tenant, not globally. Same person can be a customer of two shops. | Global email means one tenant per person. |
| D3 | Front desk | Keep the 4 spec roles. Managers do intake. | Adding `FRONT_DESK` touches every role table below. |
| D4 | SLA clock in AWAITING_APPROVAL | Pause it (the shop is not the one waiting). Resume extends `dueAt` (formula in 9.3). | No pause = customers' slowness makes shops look overdue. |
| D5 | CANCELLED / DECLINED | Both terminal, no reopen and no clone in v1 — start a new work order manually if the job needs to be redone. | Reopen adds transitions out of terminal states and SLA restart rules. |
| D6 | Technician visibility | Only jobs assigned to them. | An unassigned "pool" view adds a scope rule and a claim transition. |
| D7 | Postgres RLS | Not in v1 core. Stretch goal in Slice 9 as second layer. | Doing it now slows Slices 1-4 (per-request transaction plumbing). |
| D8 | Composite tenant FKs | Yes: DB itself refuses cross-tenant references. Needs `prisma validate` (see 2.3). | Fallback: plain FKs plus service checks. |
| D9 | Notification channel | In-app only (stored row + socket). Email sits behind an interface, not built. | Email adds provider, templates, bounce handling. |
| D10 | Who records QC | Admin/Manager only in v1 (keeps self-QC out of the technician's own hands — four-eyes principle). Technician four-eyes QC is a stretch goal. | Technician-recorded QC removes the four-eyes control unless "QC-er is not the assignee" is enforced. |
| D11 | Validation library | zod schemas in `packages/shared`, used by API (custom pipe) and web. | class-validator means DTOs duplicated in web. |
| D12 | Idempotency key on `POST /work-orders` (a retry after a lost response must not create a duplicate) | Yes: optional client-generated `Idempotency-Key`; one nullable column `WorkOrder.clientRequestId` plus `@@unique([tenantId, createdById, clientRequestId])`. Not in the schema below until you accept it. | Duplicate orders after network retries; the 9.16 "lost response" note has no remedy on create. |
| D13 | Overdue % definition | Share of orders completed in the window that finished after `dueAt`; currently-overdue open orders are reported separately (9.7). | A single blended number mixes a historical ratio with a live snapshot. |
| D14 | Who suspends a tenant (no platform-admin role exists among the 4) | Operator scripts `pnpm tenant:suspend <slug>` / `tenant:activate <slug>` in v1 (9.8). | A platform-admin role touches every role table. |
| D15 | SLA bound numbers | `targetMinutes` 15-43,200; `warnBeforeMinutes` 5 to `targetMinutes - 5`; `escalateAfterMinutes` 5-10,080. Cross-priority ordering is not enforced (9.6). | Different numbers are a one-line change; enforcing ordering adds cross-row validation. |
| D16 | Customer visibility defaults | All confirmed attachments visible; `diagnosisNote` internal; `quoteNote` customer-facing; technician identity hidden (9.12). | Showing technician names or diagnosis text changes the contract in 9.12 only. |
| D17 | Invite policy | TTL 72 h; email-on-file check at activation; no password-reset flow for any role in v1 (9.11). | Reset adds token flow, delivery channel and throttling. |
| D18 | Upload allow-list | JPEG, PNG, WebP; max 10 MiB; HEIC excluded (iPhone default, note the UX cost in the README) (9.13). | HEIC needs server-side conversion. |
| D19 | Placement of UI work no slice lists (notification inbox, settings, staff intake form) | Inbox in Slice 6; settings UI and intake form in Slice 5 (9.18). | Otherwise they stay unscheduled. |

Status: D1-D9 and D11 accepted as recommended. D10 changed from the original recommendation row (see above). D12-D19 are open; each has a recommendation and is specified accordingly in section 9.

### 0.2 Assumptions (tell me if wrong)

| ID | Assumption |
|----|-----------|
| A1 | A user belongs to exactly one tenant. |
| A2 | SLA is wall-clock time. No business-hours calendar. |
| A3 | Money is integer cents, one currency per tenant, display only (payments are a non-goal). |
| A4 | A `Customer` can exist without a login. Portal accounts are created by invitation (9.11). |
| A5 | No hard deletes anywhere. Users are deactivated, work orders end in terminal states. Needed so audit rows never dangle. **Two explicit exceptions, both for rows nothing references:** expired or used `PortalInvite` rows (9.11) and unconfirmed `Attachment` rows plus their storage objects (9.13). |
| A6 | REST lives under `/api/v1`. IDs are UUIDs. Offset pagination (`page`, `pageSize` max 100). |
| A7 | pnpm workspaces, no Turborepo. Playwright lives in a top-level `e2e/` workspace. |
| A8 | Library versions unverified. Flagged spots: Prisma 7 moved the datasource URL to `prisma.config.ts`; BullMQ job-scheduler API changed in v5; `findUnique` with extra non-unique filters needs a recent Prisma; BullMQ custom job IDs may reject `:`; `socketsLeave`/`disconnectSockets` behavior across the Redis adapter; Prisma error codes (P2002, P2003, P2025, P2034) and `createMany skipDuplicates`. Record real versions in LEDGER in Slice 0. |
| A9 | v1 runs API and BullMQ workers in one Nest process. Realtime publishing sits behind an interface so workers can split out later. |
| A10 | Changing a work order's priority recalculates `dueAt` through the single `computeDueAt` function (9.3), which includes accumulated pause time (Admin or Manager, same roles as `PATCH /work-orders/:id`). Editing SLA settings does not touch existing orders. |
| A11 | Customers see a filtered status timeline, never internal comments, internal audit actors, or SLA events. The exact contract is in 9.12. |

---

## 1. Folder structure

```
relayops/
├─ apps/
│  ├─ api/
│  │  ├─ prisma/
│  │  │  ├─ schema.prisma
│  │  │  ├─ migrations/            # incl. hand-written SQL: partial indexes, CHECK constraints, optional RLS
│  │  │  ├─ seed.ts                # runs through the tenant-context mechanism (9.15)
│  │  │  └─ seed-fixtures.ts       # deterministic fixtures reused by analytics + isolation tests (Slice 7)
│  │  ├─ scripts/                  # tenant:suspend, tenant:activate (operator scripts, 9.8)
│  │  ├─ src/
│  │  │  ├─ main.ts
│  │  │  ├─ app.module.ts
│  │  │  ├─ config/                # env validation
│  │  │  ├─ common/
│  │  │  │  ├─ tenant-context/     # AsyncLocalStorage: runInTenant(), runAsSystem(), current()
│  │  │  │  ├─ guards/             # JwtAuthGuard, RolesGuard
│  │  │  │  ├─ decorators/         # @Roles(), @CurrentUser()
│  │  │  │  ├─ filters/            # error -> { code, message, requestId } contract
│  │  │  │  ├─ pipes/              # ZodValidationPipe
│  │  │  │  └─ serializers/        # allow-list customer views + staff views (9.12)
│  │  │  ├─ prisma/                # PrismaService + tenant-scoping extension
│  │  │  ├─ auth/                  # login, refresh, logout, invite activation, token verifier (shared by REST + WS)
│  │  │  ├─ tenants/               # tenant settings, SLA settings, suspend/activate service
│  │  │  ├─ users/
│  │  │  ├─ customers/             # customers + devices
│  │  │  ├─ invites/               # PortalInvite lifecycle (Slice 8)
│  │  │  ├─ categories/
│  │  │  ├─ work-orders/           # CRUD, WorkOrderPolicy (role -> row scope), diagnosis, assign
│  │  │  ├─ workflow/              # transition service, guard conditions, recordQc(), uses shared table
│  │  │  ├─ comments/
│  │  │  ├─ audit/                 # append-only writer + history reader
│  │  │  ├─ realtime/              # Socket.IO gateway, auth middleware, RealtimePublisher
│  │  │  ├─ sla/                   # queues, dispatcher, scanner, event + deliver + sweep processors
│  │  │  ├─ maintenance/           # purge-uploads, purge-invites jobs
│  │  │  ├─ notifications/
│  │  │  ├─ analytics/             # the only module allowed raw SQL
│  │  │  ├─ uploads/               # presign / confirm / verify (S3/R2)
│  │  │  └─ health/                # liveness + readiness
│  │  └─ test/
│  │     ├─ unit/ (colocated *.spec.ts also fine)
│  │     └─ e2e/                   # Supertest + socket.io-client suites, isolation suite, customer-data canary suite
│  └─ web/
│     └─ src/
│        ├─ app/
│        │  ├─ (auth)/login, invite/activate
│        │  ├─ (staff)/board, work-orders/[id], work-orders/new, analytics, settings, notifications
│        │  └─ (portal)/jobs, jobs/[id], jobs/new
│        ├─ components/            # shadcn/ui wrappers, board, job detail
│        ├─ lib/                   # api-client (handles 409), socket client, auth
│        └─ hooks/                 # useWorkOrderBoard, useWorkOrder (socket + refetch)
├─ packages/
│  └─ shared/
│     └─ src/
│        ├─ roles.ts               # Role const + helpers
│        ├─ workflow.ts            # status enum + the transition table (pure data)
│        ├─ sla.ts                 # computeDueAt() and SLA bound constants (9.3, 9.6)
│        ├─ events.ts              # socket event names + payload types (staff and customer shapes)
│        ├─ errors.ts              # error codes
│        └─ schemas/               # zod DTO schemas, customer output schemas
├─ e2e/                            # Playwright (Slice 9)
├─ docker-compose.yml              # postgres, redis
├─ .github/workflows/ci.yml
├─ .env.example
└─ pnpm-workspace.yaml
```

Why the transition table is in `shared`: the API enforces it; the web reads the same data to
show only legal buttons. One definition, but only the server is trusted. `computeDueAt` sits there for the same
reason: create, priority change and resume must call one implementation.

---

## 2. Prisma schema

### 2.1 tenantId strategy

| Rule | Detail |
|------|--------|
| Every table except `Tenant` has `tenantId` | Non-null, indexed first in every composite index. |
| Required relations use composite FKs `(tenantId, id)` | A row in tenant A physically cannot reference a row in tenant B. Each referenced model has `@@unique([tenantId, id])`. |
| `WorkOrder` -> `Device` uses a 3-column composite FK `(tenantId, customerId, deviceId)` | The database refuses a device that does not belong to the order's customer (9.10). `Device` has `@@unique([tenantId, customerId, id])`. |
| Optional relations (assignee, actor, portal user, QC recorder) use plain FKs | Composite optional FKs fight Prisma (disconnect tries to null `tenantId`). Service-level check and a test cover them (9.9). |
| `version Int` on `WorkOrder` | Incremented on every mutation. Separate from `updatedAt`. Starts at 1 on create (9.1). |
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
  portalInvites   PortalInvite[]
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
  qcRecordedOrders WorkOrder[]     @relation("WorkOrderQcBy")
  comments        Comment[]
  attachments     Attachment[]
  auditActions    AuditLog[]
  notifications   Notification[]
  invitesCreated  PortalInvite[]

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

  tenant     Tenant         @relation(fields: [tenantId], references: [id])
  user       User?          @relation(fields: [userId], references: [id])
  devices    Device[]
  workOrders WorkOrder[]
  invites    PortalInvite[]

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
  @@unique([tenantId, customerId, id])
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
  id                   String   @id @default(uuid()) @db.Uuid
  tenantId             String   @db.Uuid
  priority             Priority
  targetMinutes        Int
  warnBeforeMinutes    Int
  escalateAfterMinutes Int

  tenant Tenant @relation(fields: [tenantId], references: [id])

  @@unique([tenantId, priority])
}

model WorkOrder {
  id                String          @id @default(uuid()) @db.Uuid
  tenantId          String          @db.Uuid
  number            Int
  customerId        String          @db.Uuid
  deviceId          String          @db.Uuid
  categoryId        String          @db.Uuid
  createdById       String          @db.Uuid
  assigneeId        String?         @db.Uuid
  title             String
  description       String
  status            WorkOrderStatus @default(SUBMITTED)
  priority          Priority        @default(NORMAL)
  diagnosisNote     String?
  quoteAmountCents  Int?
  quoteNote         String?
  approvedAt        DateTime?
  qcPassedAt        DateTime?
  qcPassedById      String?         @db.Uuid
  slaTargetMinutes  Int
  dueAt             DateTime
  slaPausedAt       DateTime?
  slaPausedTotalSec Int             @default(0)
  completedAt       DateTime?
  closedAt          DateTime?
  version           Int             @default(1)
  createdAt         DateTime        @default(now())
  updatedAt         DateTime        @updatedAt

  tenant     Tenant         @relation(fields: [tenantId], references: [id])
  customer   Customer       @relation(fields: [tenantId, customerId], references: [tenantId, id])
  device     Device         @relation(fields: [tenantId, customerId, deviceId], references: [tenantId, customerId, id])
  category   RepairCategory @relation(fields: [tenantId, categoryId], references: [tenantId, id])
  createdBy  User           @relation("WorkOrderCreator", fields: [tenantId, createdById], references: [tenantId, id])
  assignee   User?          @relation("WorkOrderAssignee", fields: [assigneeId], references: [id])
  qcPassedBy User?          @relation("WorkOrderQcBy", fields: [qcPassedById], references: [id])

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
  @@index([tenantId, confirmedAt, createdAt])
}

model PortalInvite {
  id          String    @id @default(uuid()) @db.Uuid
  tenantId    String    @db.Uuid
  customerId  String    @db.Uuid
  tokenHash   String    @unique
  email       String
  createdById String    @db.Uuid
  expiresAt   DateTime
  usedAt      DateTime?
  revokedAt   DateTime?
  createdAt   DateTime  @default(now())

  tenant    Tenant   @relation(fields: [tenantId], references: [id])
  customer  Customer @relation(fields: [tenantId, customerId], references: [tenantId, id])
  createdBy User     @relation(fields: [tenantId, createdById], references: [tenantId, id])

  @@index([tenantId, customerId])
  @@index([expiresAt])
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
| Validation status | The v1 schema passed Prisma's schema validator (Prisma 6.19 parser; a deliberately broken control schema was correctly rejected). The v1.2 deltas below (3-column device FK sharing `tenantId, customerId` with the customer relation, `qcPassedBy`, `PortalInvite`, new columns) were **not** re-run through the validator. Re-run `prisma validate` and `prisma migrate dev` in Slice 0, since the engine binaries could not be downloaded in the planning sandbox. Prisma 7 changes the datasource block (A8). |
| v1.2 schema delta | `WorkOrder.slaTargetMinutes`, `WorkOrder.qcPassedById` + `qcPassedBy` relation, the 3-column `device` relation, `Device @@unique([tenantId, customerId, id])`, `Attachment @@index([tenantId, confirmedAt, createdAt])`, the `PortalInvite` model with back-relations on Tenant, Customer and User. If D12 is accepted, add `WorkOrder.clientRequestId String?` with `@@unique([tenantId, createdById, clientRequestId])`. |
| `number` | Human-readable per-tenant order number. Allocated by atomic `UPDATE "TenantCounter" ... RETURNING` inside the create transaction. Why: `max()+1` races; a counter row only contends within one tenant on create. |
| `AuditLog.dedupeKey` | Null for normal rows (Postgres allows many NULLs under a unique index). SLA event rows set it, so the audit row is the idempotency claim (9.5). |
| `Notification` | One row per recipient. `dedupeKey` = event key + recipient id. Status meanings in 9.14. |
| Quote fields | Live on `WorkOrder`, frozen once status leaves DIAGNOSIS. No quote history in v1. |
| QC fields | `qcPassedAt` is the only field the T8 guard reads; `qcPassedById` is informational (9.4). |
| Append-only audit | No update/delete code path. Optional hardening: revoke UPDATE/DELETE on `AuditLog` for the app DB role. |
| Storage keys | `{tenantId}/{workOrderId}/{uuid}`, so a bucket policy or listing bug still sees tenant boundaries. |
| Categories | Table, not enum, so analytics groups are stable and shops can customise. Seed includes "Other". |

### 2.4 Hand-written migration SQL (not expressible in Prisma)

| Purpose | SQL idea |
|---------|----------|
| SLA scan | Partial index on `("tenantId", "dueAt")` `WHERE status NOT IN ('COMPLETED','CANCELLED','DECLINED') AND "slaPausedAt" IS NULL` |
| Sanity | `CHECK ("version" >= 1)`, `CHECK ("quoteAmountCents" >= 0)`, `CHECK ("slaPausedTotalSec" >= 0)` |
| SLA bounds (9.6) | On `SlaSetting`: `CHECK ("targetMinutes" BETWEEN 15 AND 43200)`, `CHECK ("warnBeforeMinutes" >= 5 AND "warnBeforeMinutes" <= "targetMinutes" - 5)`, `CHECK ("escalateAfterMinutes" BETWEEN 5 AND 10080)` |
| Optional (D7) | RLS policies on every tenant table, `FORCE ROW LEVEL SECURITY`, non-owner app role |

---

## 3. Workflow state machine

### 3.1 Transition table (the single source of truth)

All transitions also require: tenant match, row in the actor's scope (3.4), `expectedVersion` match, current status equals `From`. Clock effects are defined once in 9.3; the "Side effects" column names them.

| # | From | To | Who may trigger | Guard conditions | Required input | Side effects |
|---|------|----|-----------------|------------------|----------------|--------------|
| T1 | SUBMITTED | DIAGNOSIS | Admin, Manager, assigned Technician | `assigneeId` is set | none | none |
| T2 | DIAGNOSIS | AWAITING_APPROVAL | Admin, Manager, assigned Technician | `diagnosisNote` and `quoteAmountCents` present | none | pause clock: `slaPausedAt = now` (9.3) |
| T3 | AWAITING_APPROVAL | IN_PROGRESS | Customer (own order); Admin, Manager on behalf | quote present; assignee still active | on-behalf needs `reason` (e.g. "approved by phone") | `approvedAt = now`; resume clock per 9.3 |
| T4 | AWAITING_APPROVAL | DECLINED | Customer (own order); Admin, Manager on behalf | none | on-behalf needs `reason` | `closedAt = now`; fold open pause into `slaPausedTotalSec` and clear `slaPausedAt` (9.3) |
| T5 | AWAITING_APPROVAL | DIAGNOSIS | Admin, Manager, assigned Technician | none | `reason` (quote revision) | resume clock per 9.3; clear quote freeze |
| T6 | IN_PROGRESS | QUALITY_CHECK | Admin, Manager, assigned Technician | none | none | `qcPassedAt = null`, `qcPassedById = null` |
| T7 | QUALITY_CHECK | IN_PROGRESS | Admin, Manager | none | `reason` (QC notes) | `qcPassedAt = null`, `qcPassedById = null` |
| T8 | QUALITY_CHECK | COMPLETED | Admin, Manager, assigned Technician | `qcPassedAt IS NOT NULL` | none | `completedAt = closedAt = now` |
| T9 | any non-terminal | CANCELLED | Admin, Manager; Customer only from SUBMITTED (own order) | none | `reason` (mandatory) | `closedAt = now`; from AWAITING_APPROVAL, fold open pause into total and clear `slaPausedAt` (9.3) |

Not transitions (but versioned and audited): assignment changes, diagnosis/quote edits, QC pass record (9.4), priority/edit changes (9.3).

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

Comments, attachments and notifications do not bump `WorkOrder.version` (chat must not cause 409s on the board). The create path has no version check (9.1). The SLA event claim takes the row lock without bumping `version` (9.5).

### 3.5 Error contract

| HTTP | Code | When |
|------|------|------|
| 400 | VALIDATION_FAILED (+ `issues:[{path, code}]`) | Strict DTO / zod failure. Submitted values are never echoed. |
| 401 | UNAUTHENTICATED | Missing/invalid/expired token |
| 403 | FORBIDDEN / FORBIDDEN_TRANSITION | Role cannot use the endpoint / role cannot make this transition |
| 403 | TENANT_SUSPENDED | Tenant status is not ACTIVE (9.8) |
| 404 | NOT_FOUND | Missing, other tenant, or outside the actor's scope (same answer, no enumeration) |
| 404 | INVITE_INVALID | Unknown invite token (9.11) |
| 409 | STALE_VERSION (+ `currentVersion`) | Optimistic lock failure |
| 409 | CONFLICT | Prisma unique violation (P2002) |
| 409 | ALREADY_ACTIVATED, EMAIL_IN_USE, INVITE_ALREADY_USED | Invite lifecycle (9.11) |
| 410 | INVITE_EXPIRED | Expired or revoked invite (9.11) |
| 422 | INVALID_TRANSITION, GUARD_FAILED, WORK_ORDER_CLOSED | State rules |
| 422 | DEVICE_CUSTOMER_MISMATCH, INVALID_REFERENCE | Reference rules (9.10, 9.16) |
| 422 | CUSTOMER_EMAIL_REQUIRED, INVITE_EMAIL_MISMATCH | Invite rules (9.11) |
| 422 | UPLOAD_NOT_FOUND, UPLOAD_INVALID, UPLOAD_TYPE_NOT_ALLOWED, ATTACHMENT_LIMIT | Upload rules (9.13) |
| 429 | RATE_LIMITED | Throttled (login and invite activation especially) |
| 500 | INTERNAL (+ `requestId`) | Unhandled; no message, stack or SQL (9.16) |
| 503 | SERVICE_UNAVAILABLE, STORAGE_UNAVAILABLE | DB/pool down, or storage provider outage (9.16, 9.13) |

---

## 4. Tenant-scoping strategy

### 4.1 Where tenantId comes from, and how it is enforced

| Entry point | Source of tenantId | Enforcement |
|-------------|--------------------|-------------|
| REST | Signed access-token claim, verified by `JwtAuthGuard`. Never from body, query, or params. | Guard sets `TenantContext` (AsyncLocalStorage). Prisma extension reads it. DTO schemas are strict, so a stray `tenantId` field is rejected. Guard also loads the user row **and the tenant status** each request (one joined PK lookup), so deactivation, role change or tenant suspension applies immediately (9.8). |
| Socket.IO | `handshake.auth.token`, verified in connection middleware, stored in `socket.data`. | Server computes room names from `socket.data`; client never sends a tenant or room name. Every handler is explicitly wrapped in `runInTenant(...)`. Connect and `wo.subscribe` re-check user active and tenant ACTIVE. Token expiry disconnects the socket. |
| BullMQ | `tenantId` in the job payload, produced only by server code (dispatcher, scanner). | Processor checks tenant exists and is ACTIVE, then runs inside `runInTenant`. |
| Pre-auth (login, refresh, invite lookup, dispatcher listing tenants, seed) | Tenant slug from login body; refresh-token hash lookup; invite-token hash lookup; tenant list. | These few lookups use `runAsSystem()`, allowed only in the allow-list below. Greppable and reviewed. |

`runAsSystem()` allow-list (v1.2): `AuthService`, `PortalInviteService.lookupByHash`, `TenantAdminService`, the SLA and maintenance dispatchers, and `prisma/seed.ts` (9.15).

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
| 1. Prisma extension | Injects `tenantId` into `where` for find/update/delete/count/aggregate/groupBy; sets it on `create`/`createMany`; **throws if no tenant context** (fail closed). Rejects a caller-supplied different `tenantId`. **Scope is the root model of each operation only; it does not reach nested `include`/`select` relations or nested writes (9.9).** |
| 2. Composite FKs | Cross-tenant references fail at the database, including the 3-column device-customer FK (9.10). |
| 3. Raw SQL ban | `$queryRaw` / `$executeRaw` allowed only in `analytics/` through a helper that requires `tenantId`; a lint rule or CI grep fails elsewhere. The extension cannot see raw SQL, so this is the biggest hole to watch. This is the **only** raw-SQL exception; every other piece (SLA claim, scanner, purge jobs) stays inside Prisma. |
| 4. Row policy | `WorkOrderPolicy.scope(user)`: Admin/Manager `{}`; Technician `{ assigneeId: user.id }`; Customer `{ customer: { userId: user.id } }`. Applied to list, get, history, comments, uploads, and socket subscribe. |
| 5. Nested-access rules | No nested writes; shared `select` constants for user relations; CI grep fails on nested `connect`/`connectOrCreate`/nested `create` keys in services (9.9). |
| 6. Tests | Slice 1: route-level cross-tenant test. Slice 9: generated matrix that walks every REST route with tenant B's token against tenant A ids, plus socket and job suites, plus the customer-data canary suite (9.12). |
| 7. RLS (D7) | Optional second wall. |

Optional-FK gap: `assigneeId`, `actorId`, `qcPassedById`, `Customer.userId` are plain FKs, so the service must verify the target user belongs to the same tenant. One explicit test each.

---

## 5. Endpoints

Roles: **A** Admin, **M** Manager, **T** Technician, **C** Customer. `T*` = assigned jobs only. `C*` = own jobs only. All mutating work-order calls take `version` in the body (except create, 9.1). Prefix `/api/v1`. Customer-reachable responses use the allow-list views in 9.12.

### Auth and config

| Method | Path | Roles | Notes |
|--------|------|-------|-------|
| POST | /auth/login | public | `{tenantSlug, email, password}`, throttled; refuses suspended tenants |
| POST | /auth/refresh | public (cookie) | Rotates refresh token; refuses suspended tenants |
| POST | /auth/logout | any | Revokes session |
| POST | /auth/portal-invite/activate | public | `{token, email, password, name?}`, throttled per IP and per token hash (9.11, Slice 8) |
| GET | /auth/me | any | Customer shape per 9.12 |
| GET | /tenant | A, M | |
| PATCH | /tenant | A | Name, timezone (IANA names only, validated; 9.17) |
| GET | /sla-settings | A, M | |
| PUT | /sla-settings/:priority | A | All three fields required, bounds per 9.6 |
| GET | /categories | A, M, T, C | |
| POST, PATCH | /categories, /categories/:id | A, M | |
| GET | /users | A, M | |
| POST | /users | A | Create staff |
| PATCH | /users/:id | A | Role, name, active (no delete). Deactivation or role change revokes refresh sessions and disconnects the user's sockets (9.8) |

### Customers and devices

| Method | Path | Roles | Notes |
|--------|------|-------|-------|
| GET, POST | /customers | A, M | |
| GET, PATCH | /customers/:id | A, M | |
| POST | /customers/:id/portal-invite | A, M | Issues an invite and returns `inviteUrl` once (9.11, Slice 8) |
| GET, POST | /customers/:id/devices | A, M, C* | C only for own record |
| PATCH | /devices/:id | A, M | `customerId` is not changeable (9.10) |

### Work orders

| Method | Path | Roles | Notes |
|--------|------|-------|-------|
| GET | /work-orders | A, M, T*, C* | Filters: status, assigneeId, priority, overdue, q; paged. Customers may use only `status` and `q` (others get 400, 9.12) |
| POST | /work-orders | A, M, C | Customer: identity from session, priority forced NORMAL. No `version` accepted; server starts at 1 (9.1). Device must belong to the order's customer (9.10) |
| GET | /work-orders/:id | A, M, T*, C* | |
| PATCH | /work-orders/:id | A, M | title, description, priority, category. **`status` is not writable here.** Priority change recomputes `dueAt` (9.3). `customerId` and `deviceId` are not editable |
| POST | /work-orders/:id/assign | A, M | `assigneeId` must be an active technician in the tenant; triggers socket revocation for the old assignee (9.2) |
| PUT | /work-orders/:id/diagnosis | A, M, T* | Diagnosis note + quote; only in DIAGNOSIS |
| POST | /work-orders/:id/transitions | per table 3.1 | `{to, reason?, version}` |
| POST | /work-orders/:id/qc | A, M | `{passed: boolean, notes?: string, version}`; contract in 9.4 |
| GET | /work-orders/:id/history | A, M, T*, C* | Customer gets `[{toStatus, at}]` only (9.12) |
| GET, POST | /work-orders/:id/comments | A, M, T*, C* | Customer sees and posts only `CUSTOMER` visibility |

### Attachments, notifications, analytics

| Method | Path | Roles | Notes |
|--------|------|-------|-------|
| POST | /work-orders/:id/attachments/presign | A, M, T*, C* | `{contentType, sizeBytes}`; creates unconfirmed row, returns upload URL (9.13) |
| POST | /work-orders/:id/attachments/:attId/confirm | same | Verifies the object against storage, then marks `confirmedAt` (9.13) |
| GET | /work-orders/:id/attachments | same | Customers see confirmed only |
| GET | /attachments/:id/download-url | same | 60 s signed URL, confirmed attachments only |
| GET | /notifications | A, M, T | Own only |
| POST | /notifications/:id/read, /notifications/read-all | A, M, T | Own only |
| GET | /analytics/completion-time | A, M | Metric 1 (9.7) |
| GET | /analytics/throughput-by-technician | A, M | Metric 2 (9.7) |
| GET | /analytics/overdue-rate | A, M | Metric 3 (9.7) |
| GET | /analytics/top-categories | A, M | Metric 4 (9.7) |
| GET | /analytics/awaiting-approval | A, M | Metric 5, snapshot (9.7) |
| GET | /analytics/workload | A, M | Metric 6, snapshot (9.7) |
| GET | /health/live, /health/ready | public | Liveness (process) and readiness (DB + Redis) (9.16) |

Metrics 1-4 take `from`, `to` (half-open `[from, to)`, UTC; date-only values are tenant-local per 9.17). Metrics 5 and 6 are snapshots, ignore `from`/`to` and return `asOf`. Raw SQL allowed here only, tenant id passed by the helper.

---

## 6. Socket.IO design

Namespace `/realtime`. Server-to-client broadcast plus subscribe/unsubscribe only. **All mutations go through REST.** Why: one validated path for RBAC, versioning, and tests, and `409` semantics stay simple. Spec's "RBAC on socket events" is satisfied by guarding connect and subscribe.

### Rooms

| Room | Who joins | Carries |
|------|-----------|---------|
| `t:{tenantId}:all` | Every authenticated socket on connect | Nothing is emitted to it in normal operation; used for `disconnectSockets` on tenant suspension (9.8) |
| `t:{tenantId}:staff` | Admin, Manager on connect (server-decided) | Board events for every order |
| `u:{tenantId}:{userId}` | Every user on connect | Their assignments, their own orders (customer), their notifications |
| `wo:{tenantId}:{woId}:staff` | A, M, T* after `wo.subscribe` + policy check | Detail-view events incl. internal comments |
| `wo:{tenantId}:{woId}:cust` | C* after `wo.subscribe` + policy check | Detail-view events, customer-visible payloads only (9.12) |

Tenant id is part of every room name and clients never name rooms, so cross-tenant joins are structurally impossible. A client may hold at most 50 job-room subscriptions per socket.

### Events

The Payload column shows the **staff** payload. For rooms written `wo:*`, the staff payload goes to `:staff` and the customer payload (9.12) goes to `:cust`. The publisher builds both payloads separately; it never reuses the staff object for customers.

| Event | Direction | Payload (staff) | Room(s) |
|-------|-----------|-----------------|---------|
| `wo.subscribe` | C to S | `{workOrderId}` (ack `{ok}` or `{ok:false, code}`) | n/a |
| `wo.unsubscribe` | C to S | `{workOrderId}` | n/a |
| `workorder.created` | S to C | `{id, number, status, priority, assigneeId, dueAt, version}` (`version: 1`) | staff; creator/customer `u:` |
| `workorder.updated` | S to C | `{id, version, patch}` | staff; assignee `u:`; customer `u:`; `wo:*` |
| `workorder.status_changed` | S to C | `{id, from, to, version, reason?}` | same as above |
| `workorder.assigned` | S to C | `{id, fromAssigneeId, toAssigneeId, version}` | staff; old and new assignee `u:`; `wo:*` (old assignee excluded from `wo:` room, 9.2); customers get an empty `workorder.updated` instead |
| `workorder.quote_decided` | S to C | `{id, decision: APPROVED\|DECLINED, via, version}` | staff; assignee `u:`; `wo:*` |
| `comment.created` | S to C | `{id, workOrderId, authorId, visibility, body, createdAt}` | INTERNAL: `wo:*:staff` only. CUSTOMER: both `wo:*` rooms |
| `notification.created` | S to C | `{id, type, workOrderId, createdAt}` | recipient `u:`; never customers |

Rules:

| Rule | Why |
|------|-----|
| Payloads carry `version`; the client applies an event only if `version === local + 1`, else refetches. An event for an unknown order id triggers a single-order refetch. | Detects missed or reordered events without sequence tracking. |
| Events are emitted after DB commit, never inside the transaction. | A rollback must not leave phantom events. |
| On reconnect the client refetches the board and the notification inbox. | Events during disconnect are not replayed (no outbox in v1). |
| Server disconnects when the access token expires; client reconnects with a fresh token. | Bounds role staleness to 15 min. Immediate cases (deactivation, role change, suspension) disconnect explicitly (9.8). |
| Reassignment, deactivation and role change actively remove sockets from rooms (9.2, 9.8). | Blocking re-subscribe alone leaves an existing subscription live. |
| Redis adapter (`@socket.io/redis-adapter`) from day one. | Lets the API scale past one instance without redesign, and makes `socketsLeave`/`disconnectSockets` work across instances. |
| Customer payloads never include `reason`, actor identifiers, `via` or internal fields (9.12). | Supersedes the earlier "assume a customer may read `reason`" rule; redaction is now structural, via allow-list serializers. |
| Handlers never throw; failures ack `{ok:false, code}`. Auth failure on connect yields `connect_error` with `TOKEN_EXPIRED` or `UNAUTHENTICATED`. | See 9.16. |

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
| `sla` / `sweep` | Repeatable, every 5 min, per ACTIVE tenant | `{tenantId}` | jobId `sweep_{tenantId}_{bucket}` | 3, backoff 5 s |
| `maintenance` / `purge-uploads` | Repeatable every 15 min, per ACTIVE tenant | `{tenantId}` | jobId `purge_{tenantId}_{bucket}` | 3, backoff |
| `maintenance` / `purge-invites` | Repeatable daily, per ACTIVE tenant | `{tenantId}` | jobId `purgeinv_{tenantId}_{bucket}` | 3, backoff |

`sweep` re-enqueues `deliver_{id}` for notifications still PENDING after 5 min with `attempts < 5`; this recovers claims whose enqueue was lost (the v1.1 scanner-skip rule would otherwise leave them stuck). Compare-and-set on status keeps it idempotent. `removeOnComplete` and `removeOnFail` are bounded.

### Thresholds (per tenant and priority, from `SlaSetting`; bounds in 9.6)

| Type | Fires when | Recipients |
|------|-----------|------------|
| SLA_APPROACHING | `dueAt - warnBeforeMinutes <= now < dueAt` | Assigned technician |
| SLA_OVERDUE | `now >= dueAt` | All active managers |
| SLA_ESCALATED | `now >= dueAt + escalateAfterMinutes` | All active managers and admins |

Scan runs one Prisma query per priority (4 per tenant) over open, unpaused orders. That avoids raw SQL and uses the partial index from 2.4. Worst-case lag is about one scan interval. The scanner skips orders whose event key already has an AuditLog claim (v1.1 amendment).

### Idempotency design

Event key = `sla_{workOrderId}_{type}_{dueAtEpochSec}`. It includes `dueAt` so a legitimately moved deadline (clock resume, priority change) re-arms the warning, while retries of the same deadline never duplicate. The "threshold" dimension from the spec is the pair (`type`, `dueAt`); editing `warnBeforeMinutes` never re-fires an already-claimed warning.

| Step | What happens | Why duplicates are impossible |
|------|--------------|-------------------------------|
| 1 `event` job: claim transaction | Defined in full in 9.5: lock-and-validate the order with one conditional `updateMany`, re-read state in the same transaction, claim with `auditLog.createMany skipDuplicates`, create notification rows with `createMany skipDuplicates`. | Unique `(tenantId, dedupeKey)` makes the claim atomic. The audit row and the notifications commit or roll back together. State is read only inside the claiming transaction. |
| 2 | After commit, enqueue one `deliver` job per new notification. | BullMQ jobId is a convenience only; once a finished job is removed the id can be reused, so the database is the source of truth. Lost enqueues are recovered by `sweep`. |
| 3 `deliver` job | Emit to `u:{t}:{recipientId}`; then `UPDATE Notification SET status=SENT WHERE id AND status <> SENT`. "SENT" semantics in 9.14. | Retries re-deliver at most the same row; the client dedupes by notification id. |
| Final failure | Status `FAILED`, `attempts` recorded, audit `SLA_NOTIFICATION_FAILED`, Sentry event. | Failures stay visible; not silently retried forever. |

Honest limit: delivery is at-least-once (a crash between socket push and the status update can resend). Creation is exactly-once. The Slice 6 tests assert exactly one `Notification` row and one audit row after forced retries, and that state is read inside the claiming transaction (9.5).

Workers wrap each job in `runInTenant(payload.tenantId)`, so the same extension that guards REST guards jobs. A suspended tenant's jobs are no-ops (9.8).

---

## 8. Top 9 risks

| # | Risk | How the design addresses it | Proven by |
|---|------|-----------------------------|-----------|
| 1 | Cross-tenant data leak (missed filter, raw SQL, nested relations) | Fail-closed Prisma extension, composite FKs, raw-SQL ban outside analytics, no nested writes, optional RLS | Slice 1 route test; Slice 9 generated REST/WS/job matrix |
| 2 | Lost update on concurrent edits | `version` + `UPDATE ... WHERE version` inside a transaction, 409 + refetch; create path defined (9.1) | Slice 4: two parallel updates, exactly one wins |
| 3 | State machine bypass (generic PATCH of status, QC skip) | `status` not writable via PATCH; one `WorkflowService`; `qcPassedAt` guard on T8 with one writer (9.4); transition table in one place | Slice 3: test every from/to pair (8x8) plus QC-bypass and QC contract tests |
| 4 | Duplicate or missed SLA notifications; SLA clock drift | DB unique claim on event key, `dueAt` in key, claim reads state under a row lock (9.5), single `computeDueAt` (9.3), bounded thresholds (9.6), backoff retries, sweep, partial index, per-tenant fan-out | Slice 6: forced retry yields one notification; race test aborts a stale claim |
| 5 | Socket leakage (wrong room, internal comments to customers, stale subscription or token) | Server-chosen rooms with tenant in the name, subscribe authorized by `WorkOrderPolicy`, staff/customer room split, allow-list customer serializers (9.12), `socketsLeave` on reassignment (9.2), disconnect on suspension/deactivation (9.8), disconnect on token expiry | Slice 4: reassignment and suspension socket tests; Slice 9: socket.io-client tests per role plus the canary suite |
| 6 | In-tenant IDOR and stale privileges (technician sees others' jobs, customer sees others') | Policy scope in every query, 404 for out-of-scope, user row and tenant status loaded per request | Slice 2/9: role-by-route matrix |
| 7 | Audit gaps or tampering | Audit row written in the same transaction as the change, append-only code path, optional DB revoke | Slice 3: rollback test shows no orphan state or audit row |
| 8 | Realtime and DB drift (lost or out-of-order events) | Emit after commit, version-gap detection, refetch on reconnect; outbox deliberately deferred | Slice 5: simulated dropped event triggers refetch |
| 9 | Attachment leakage or orphaned/forged uploads (wrong tenant's bucket path, unconfirmed uploads piling up, mislabelled files) | Storage key embeds `{tenantId}/{workOrderId}/{uuid}`, presign/confirm two-step with HEAD + magic-byte verification (9.13), `WorkOrderPolicy` scope on attachment routes, TTL purge | Slice 8: presign/confirm flow, rejection and purge tests, storage-key tenant isolation test (upload as tenant A, attempt fetch as tenant B -> 404) |

Deferred on purpose (say so in the README): outbox pattern, business-hours SLA, multi-instance worker split, email delivery, quote history, delivery-confirmed notifications, password reset.

---

## 9. Gap-fill specifications (v1.2)

One subsection per spec requirement, numbered to match the 18 gap-fill items. Where a rule was already correct in sections 1-8, a section note says so.

### 9.1 Version check on create

| Aspect | Rule |
|---|---|
| Version source | Server sets `version = 1` (column default). The create DTO is strict, so a client-sent `version` gets `400 VALIDATION_FAILED`. |
| 409 on create | Impossible: create is an INSERT with no `WHERE version` clause and nothing to compare against. |
| What can conflict | `(tenantId, number)`, prevented by counter allocation in the same transaction (2.3). A unique violation there is a bug (500). Double-submit duplicates are decision D12. |
| Transaction | One transaction: allocate number -> `computeDueAt` (9.3) -> insert WorkOrder (v1) -> audit `WORK_ORDER_CREATED` (`versionAfter = 1`). `workorder.created` is published after commit with `version: 1`. |
| Assignment on create | Not accepted. Use `POST /assign`, which produces version 2. Why: one path for assignee validation, the ASSIGNED audit row and the event. |
| Client | The first mutation sends `version: 1`. `workorder.created` is always applied as an insert. Any event for an unknown id triggers a single-order refetch (extends the version-gap rule in section 6). |

### 9.2 Socket revocation on reassignment

Run these steps after commit, in order, inside `RealtimePublisher`:

| Step | Action |
|---|---|
| 1 | `io.in('u:{t}:{oldAssigneeId}').socketsLeave('wo:{t}:{woId}:staff')`. It covers every tab of that user and works across instances through the Redis adapter (check docs for your version). |
| 2 | Emit `workorder.assigned`. To the `wo:` room, emit with `.except('u:{t}:{oldAssigneeId}')` as a second defense in case the leave propagates after the emit. The old assignee still gets it through their `u:` room, so their UI drops the job. |
| 3 | Later events (internal comments, status changes) go to the `wo:` room, which the old assignee is no longer in. |

The same call is used when a user is deactivated or changes role (9.8). The subscribe-time policy check stays as the re-entry barrier: a re-subscribe by the old assignee gets ack `{ok:false, code:'NOT_FOUND'}`.

**Test (Slice 4):** technician A subscribes to a job in two tabs; a manager reassigns it to technician B; the manager then posts an internal comment and transitions the job. A's sockets receive only `workorder.assigned` via `u:` and nothing from the `wo:` room; A's re-subscribe is refused.

### 9.3 SLA clock: one formula for pause and priority

Previously T3/T5 added the pause to `dueAt` incrementally while A10 recomputed from `createdAt`, which would silently drop pause time after a priority change. Fix: one pure function, and nothing does incremental `dueAt +=` any more.

`computeDueAt = createdAt + slaTargetMinutes x 60 s + slaPausedTotalSec` (in `packages/shared/src/sla.ts`, unit-tested, used by create, priority change and resume). It always returns a whole-second timestamp — any sub-second remainder on `createdAt` is floored away — so a `dueAt` reconstructed from `dueAtEpochSec` (section 7, 9.5) compares equal to the stored value whenever nothing has changed.

| Field | Meaning |
|---|---|
| `slaTargetMinutes` | Snapshot of `SlaSetting.targetMinutes` for the current priority. Set only at create and on priority change. Why: A10 says editing SLA settings must not touch existing orders, so recomputation can't read live settings. |
| `slaPausedAt` | Non-null only while AWAITING_APPROVAL. It equals the time that state was entered. |
| `slaPausedTotalSec` | Completed pause time in whole seconds. It only grows. |
| `dueAt` | Stored deadline. Trusted only when `slaPausedAt IS NULL`. The scanner ignores paused orders (partial index, 2.4). |

**Invariant:** whenever `slaPausedAt IS NULL`, `dueAt == computeDueAt(order)`.

| Event | Effect |
|---|---|
| Create | `slaTargetMinutes` = current setting, `slaPausedTotalSec = 0`, `dueAt = computeDueAt`. |
| T2 (pause) | `slaPausedAt = now`. `dueAt` is left alone. |
| T3, T5 (resume) | `slaPausedTotalSec += floor(now - slaPausedAt)`; `slaPausedAt = null`; `dueAt = computeDueAt`. |
| T4, T9 from AWAITING_APPROVAL | Fold the open pause into the total and clear `slaPausedAt`, so the invariant holds on closed orders. |
| Priority change, running | Update priority and `slaTargetMinutes`, then `dueAt = computeDueAt`. |
| Priority change, paused | Update priority and `slaTargetMinutes` only. `dueAt` is recomputed at resume. |
| Terminal order | No recompute. Priority edits get `422 WORK_ORDER_CLOSED`. |
| SLA settings edit | Existing `dueAt` and `slaTargetMinutes` are untouched. Warn and escalate offsets apply from the next scan. |

Every row above is a version-bumping mutation (3.4), so pause, resume and priority edits serialize on `version` and cannot interleave.

**Worked example:** created 09:00, target 480 min, so due 17:00. Paused 10:00 to 12:00, so due 19:00. Priority becomes HIGH (240 min) at 13:00, so due = 09:00 + 4 h + 2 h = **15:00**. The old A10 rule would give 13:00 and lose the pause.

The event key includes `dueAt`, so any legitimate move re-arms the warning (section 7).

### 9.4 QC contract and the T8 guard

| Item | Definition |
|---|---|
| Guard field | T8 reads only `WorkOrder.qcPassedAt IS NOT NULL`. |
| Writer | `WorkflowService.recordQc()` is the sole writer. The field is not writable via PATCH, diagnosis or transitions (strict DTOs). T6 and T7 clear it. |
| Companion field | `qcPassedById` (optional plain FK with a same-tenant service check, per 2.1). It is set and cleared together with `qcPassedAt`; the guard does not read it. |
| Endpoint | `POST /work-orders/:id/qc` with `{ passed: boolean, notes?: string, version: int }`. `notes` is required (1-2000 chars) when `passed=false` and optional when true. Roles: Admin, Manager (D10). Status must be QUALITY_CHECK, else `422 INVALID_TRANSITION`. |
| `passed=true` | One transaction: version check -> set `qcPassedAt`/`qcPassedById` -> version+1 -> audit `QC_RECORDED {passed:true, notes}`. Status is unchanged. If `qcPassedAt` is already set, `422 GUARD_FAILED`; re-QC requires T7 first. |
| `passed=false` | Calls T7 internally with `reason = notes`. One transaction, one version bump, audit `QC_RECORDED {passed:false, notes}` plus `STATUS_CHANGED`. |
| T7 via `/transitions` | `{to: IN_PROGRESS}` from QUALITY_CHECK requires `reason`, the same text as `notes`. Both entry points call the same service method. |

**Tests (Slice 3):** T8 with `qcPassedAt` null -> `422 GUARD_FAILED`; QC pass -> T8 succeeds; QC fail -> status IN_PROGRESS, `qcPassedAt` null, T8 impossible; T6 and T7 clear the field; a technician calling `/qc` gets 403; a unit test asserts the T8 guard's field name equals the field `recordQc()` writes.

### 9.5 SLA event claim (the full `event` job transaction)

All of this runs in one `$transaction` in the `sla/event` processor. The default READ COMMITTED level is enough because of the row lock in step 1. State is only ever read inside this transaction; the scanner's and payload's values are hints.

| # | Step | Why |
|---|---|---|
| 1 | `workOrder.updateMany({ where: { id, status notIn terminal, slaPausedAt: null, dueAt: new Date(payload.dueAtEpochSec * 1000) }, data: { updatedAt: now } })`. Count 0 means a stale event: write nothing and finish the job successfully. | The state check and the row lock are one statement. A concurrent pause, priority change or completion either already committed (count 0) or waits for us. No `version` bump, so users never see a spurious 409. It stays inside Prisma, so no raw-SQL exception. |
| 2 | Re-read the order in the same transaction (assignee, priority) and resolve recipients (active users). | This is the state the claim acts on. |
| 3 | Claim: `auditLog.createMany({ data: [{..., dedupeKey}], skipDuplicates: true })`. Count 1 means claimed. Count 0 means a duplicate: exit with nothing else written. | `ON CONFLICT DO NOTHING`. "On unique violation, continue" cannot work, because a failed statement aborts the whole Postgres transaction. |
| 4 | If claimed: `notification.createMany(skipDuplicates)`, one row per recipient, key `{eventKey}_{recipientId}`. | Audit row and notifications commit or roll back together. |
| 5 | After commit: enqueue `deliver_{id}` jobs for the new rows. | Lost enqueues are recovered by `sweep` (section 7, 9.16). |

**Tests (Slice 6):** (1) pause committed between scan and processing -> zero audit rows, zero notifications; (2) deterministic race: a test transaction holds an uncommitted `slaPausedAt` update, the processor blocks, then the test commits, and the processor aborts with zero rows; (3) a forced double run -> one audit row and one notification per recipient.

### 9.6 SLA threshold bounds

| Field | Min | Max | Rule |
|---|---|---|---|
| `targetMinutes` | 15 | 43,200 (30 d) | integer |
| `warnBeforeMinutes` | 5 | `targetMinutes - 5` | integer. The warning always fires at least 5 min after creation. |
| `escalateAfterMinutes` | 5 | 10,080 (7 d) | integer |

**Why a 5-minute floor:** the scan runs every 60 s. Smaller values can fire in the same scan as the previous stage, or late.

| Layer | Enforcement |
|---|---|
| API | zod schema in `shared`, also used by the settings form. `PUT /sla-settings/:priority` requires all three fields (no partial update, because `warn` depends on `target`). Violations get `400 VALIDATION_FAILED`. |
| DB | `CHECK` constraints in the 2.4 migration. |
| Rows | Exactly 4 per tenant, created with the tenant (seed included). There is no delete endpoint, so a missing row cannot occur. |

Thresholds apply to existing orders at the next scan. Cross-priority ordering (URGENT <= HIGH <= ...) is not enforced (D15).

### 9.7 Analytics formulas

**Common rules:**
- Windows are half-open `[from, to)` in UTC (date inputs per 9.17). The default is the last 30 days, the maximum is 366 days, and `from < to` is required.
- "Open" means status not in COMPLETED, CANCELLED or DECLINED.
- Durations are whole seconds and ratios are 0-1.
- An empty population returns `value: null, sampleSize: 0`, never 0.
- Metrics 5 and 6 are snapshots: they ignore `from`/`to` and return `asOf`.
- Raw SQL lives only in `analytics/` (the single raw-SQL exception, 4.3 layer 3).

| # | Metric | Population | Formula | Notes |
|---|---|---|---|---|
| 1 | Avg completion time | COMPLETED, `completedAt` in window | `AVG(EXTRACT(EPOCH FROM completedAt - createdAt) - slaPausedTotalSec)` | Excludes only customer-approval wait. Cancelled and declined orders are excluded. Returns `{avgSeconds, sampleSize}`. |
| 2 | Completed per technician | Same as 1 | `COUNT(*) GROUP BY assigneeId` (assignee at completion) | Lists every technician who is active or has at least one completion, with zeros shown. Sorted by count desc, then name. |
| 3 | Overdue % | Same as 1 | `late = completedAt > dueAt`, `overdueRate = COUNT(late) / COUNT(*)` | `dueAt` is the final value after pauses and priority changes. Also returns `openOverdueNow` = open, unpaused orders with `dueAt < asOf`; it is not part of the ratio (D13). |
| 4 | Top categories | All orders with `createdAt` in window, any status | `COUNT(*) GROUP BY categoryId`, top 5, `share = count / total created` | Ties broken by name ascending. |
| 5 | Awaiting approval | Snapshot: status AWAITING_APPROVAL | `count`; `oldestWaitSeconds = asOf - MIN(slaPausedAt)` | `slaPausedAt` is the entry time (9.3 invariant). Null if the count is 0. |
| 6 | Workload | Snapshot: open orders | `COUNT(*) GROUP BY assigneeId, status`, plus an unassigned bucket | AWAITING_APPROVAL counts toward the technician. Active technicians always appear. `total` is the sum per technician. |

Slice 7 copies these formulas into LEDGER design decisions, per its done-when.

### 9.8 Tenant suspension: immediate invalidation

| Surface | Mechanism |
|---|---|
| REST | `JwtAuthGuard` loads the user and `tenant.status` in one joined query per request. If the tenant is not ACTIVE -> `403 TENANT_SUSPENDED`. No caching, because immediacy is the requirement. |
| Login, refresh, invite activation | Each checks tenant status and refuses with `403 TENANT_SUSPENDED`. |
| Refresh sessions | `TenantAdminService.suspend()` sets `SUSPENDED` and revokes every `RefreshSession` of the tenant in the same transaction. |
| Open sockets | After commit: `io.in('t:{tenantId}:all').disconnectSockets(true)`. Room `t:{tenantId}:all` is joined by every socket on connect (the staff room excludes technicians and customers). |
| Socket handlers | Connect middleware and `wo.subscribe` re-check user active and tenant ACTIVE (PK lookups). This catches a missed disconnect. |
| BullMQ | Dispatchers list only ACTIVE tenants and processors check at start (4.1). At most one in-flight job can finish after suspension. |
| Who suspends | No platform-admin role exists among the 4. v1 uses operator scripts `pnpm tenant:suspend <slug>` and `tenant:activate <slug>` under `runAsSystem()` (D14). |
| Reactivation | Status goes back to ACTIVE. Revoked sessions stay revoked, so users log in again. |
| Single user | On deactivation or role change in `PATCH /users/:id`, revoke their refresh sessions and `io.in('u:{t}:{id}').disconnectSockets(true)`. This closes the up-to-15-minute socket staleness; token-expiry disconnect remains the backstop. |

Why: tenant status is the one authorization fact that can change without the token changing, so token claims alone are never trusted for it. This also answers working rule 9 (what happens to an already-logged-in session when role or tenant status changes mid-session): REST applies it on the next request, sockets are disconnected immediately, refresh is refused.

**Tests:** Slice 1: existing token, login and refresh each get 403 after suspension. Slice 4: a connected socket is disconnected and a reconnect is refused. Slice 6: a job for a suspended tenant is a no-op.

### 9.9 Nested include and relation filters

Section 4.3 layer 1 scopes only the root model of each Prisma operation. It does not cover nested `include`/`select` relations or nested writes. Confirm against your pinned Prisma version in Slice 0.

| Case | Covered by | Rule |
|---|---|---|
| Nested read, required relation (customer, device, category, createdBy, comment->workOrder) | Composite FK (D8) plus root `tenantId` | No per-relation check needed. |
| Nested read, optional plain-FK relation (assignee, actor, qcPassedBy, `Customer.user`) | Write-time same-tenant service check (one test per FK, from the v1.1 amendments) | Each relation needs its own check. |
| Relation filter in `where` (policy `customer: { userId }`) | Root `tenantId` plus composite FK | Allowed. |
| Nested writes (`connect`, `connectOrCreate`, nested `create`/`update` in `data`) | Not covered | **Banned.** Every write is a root operation per model. CI grep fails on these keys in services. |
| `include`/`select` shape | n/a | User relations use shared `select: {id, name}` constants, never `include: { assignee: true }`. This prevents leaking `passwordHash` and email, and helps 9.12. |

### 9.10 Device ownership vs the work order's customer

The v1 schema proved only that device and customer share a tenant. The v1.2 schema (2.2) adds `Device @@unique([tenantId, customerId, id])` and a 3-column FK on `WorkOrder.device` alongside the 2-column customer FK.

| Layer | Rule |
|---|---|
| DB | The 3-column composite FK means a mismatched (customer, device) pair cannot be inserted. |
| Service | On create, a staff mismatch gets `422 DEVICE_CUSTOMER_MISMATCH`. A customer's `customerId` comes from the session, and a device that is not theirs gets 404. |
| Immutability | `customerId` and `deviceId` are not in the PATCH DTO, and `PATCH /devices/:id` cannot change `customerId`. A wrong pair means cancel and recreate. |
| Tests (Slice 2) | Staff mismatch -> 422. Customer using another customer's device -> 404. A direct DB insert of a mismatched pair is rejected, which proves the FK. |

The field overlap between the two relations needs `prisma validate` (A8, 2.3).

### 9.11 Customer invitation lifecycle (Slice 8)

Model: `PortalInvite` (2.2). Preconditions, issue, delivery, verification, activation, failures and cleanup:

| Stage | Rule |
|---|---|
| Preconditions (`POST /customers/:id/portal-invite`, A/M) | The customer has no `userId` (else `409 ALREADY_ACTIVATED`). `Customer.email` is set (else `422 CUSTOMER_EMAIL_REQUIRED`), because portal login is `tenantSlug + email + password` (D2). No user already has that email in the tenant (`409 EMAIL_IN_USE`). The tenant is ACTIVE. |
| Issue | 32 CSPRNG bytes, base64url. Only the SHA-256 hash is stored. `expiresAt = now + 72 h` (`INVITE_TTL_HOURS`). Prior unused invites for the customer are revoked in the same transaction. |
| Delivery | D9: no email in v1. The response returns `inviteUrl` **once**, with the token in the URL fragment so it stays out of server logs and Referer. Staff hand it to the customer. The raw token is never stored, logged, audited or returned by a GET. An `InviteDelivery` interface has a `ManualDelivery` default, and an email implementation is deferred. |
| Identity verification | Possession of the single-use token, plus the customer typing the email on file (case-insensitive match against `invite.email`). The real protection is token entropy, a 72 h TTL, single use and staff hand-delivery. The email check is a weak second factor. |
| Activate | `POST /auth/portal-invite/activate` is public, with `{token, email, password, name?}`, throttled per IP and per token hash. The invite is looked up by hash via `runAsSystem()` (pre-auth, like refresh), then the rest runs in `runInTenant`. One transaction: claim `portalInvite.updateMany WHERE usedAt null, revokedAt null, expiresAt > now` (count must be 1, an atomic single-use claim) -> create the CUSTOMER user -> set `Customer.userId`. It returns `204`, and the customer then logs in normally. |
| Failures | Unknown token: `404 INVITE_INVALID`. Expired or revoked: `410 INVITE_EXPIRED`. Already used: `409 INVITE_ALREADY_USED`. Email mismatch: `422 INVITE_EMAIL_MISMATCH` (does not burn the token, counts toward the throttle, and 5 failures revoke the invite). Distinguishing these is safe because only a holder of a 256-bit token can reach them. |
| Re-invite | A new POST revokes the previous invite. Activated customers cannot be re-invited. Locking out is `PATCH /users/:id isActive=false`. |
| Cleanup | Used or expired invites older than 30 days are purged by `maintenance/purge-invites`. This is an explicit exception to A5, since they have no dependents. |
| Audit | `AuditLog` is per work order, so invites are structured log events (`invite.issued`, `invite.activated`, `invite.rejected`), never with the token. |

### 9.12 Customer-facing data contract

**Rule:** customer payloads are built by allow-list serializers (strict zod output schemas in `shared`), never by stripping fields from the staff object. The publisher builds two payloads per event (`staff`, `customer|null`) and never reuses the staff object.

**Never sent to a customer, on any endpoint or event:**
- `assigneeId` or any assignee object, `createdById`, `actorId`, `actorRole`, `uploadedById`, and `authorId` on non-customer comments.
- INTERNAL comments in any form, including counts.
- Audit metadata: `metadata`, `versionAfter`, `dedupeKey`, `via`, SLA events, and status-change `reason` text.
- `dueAt`, `priority`, `slaTargetMinutes`, `slaPaused*`, `qcPassedAt`, `qcPassedById`.
- `diagnosisNote`, which is internal.
- `storageKey`.

**Allowed `CustomerWorkOrderView`:** `id, number, title, description, status, category{id,name}, device{id,type,brand,model,serialNumber}, quoteAmountCents, quoteNote, approvedAt, completedAt, closedAt, createdAt, version`. `version` stays because customers send it on T3/T4/T9. `quoteNote` is customer-facing text and must be written assuming the customer reads it (D16).

| Endpoint | Customer behavior |
|---|---|
| `GET /work-orders`, `/:id` | `CustomerWorkOrderView`. Filters `assigneeId`, `priority` and `overdue` are rejected with 400 (they would act as a leak oracle). `status` and `q` are allowed. |
| `POST /work-orders` | Accepts `deviceId` (own), `categoryId`, `title`, `description`. `priority`, `assigneeId` and `customerId` are rejected by the strict DTO. |
| `POST /transitions` | `{to, version, reason?}`. The error messages are generic. |
| `GET /history` | `[{toStatus, at}]` only. No actor, reason, assignment, QC or SLA rows. |
| `GET/POST /comments` | Only CUSTOMER visibility. Shape is `{id, body, createdAt, from: 'YOU'|'SHOP'}`. POST forces CUSTOMER visibility. |
| Attachments | Confirmed only, as `{id, contentType, sizeBytes, createdAt}`. |
| `GET /customers/:id/devices`, `/auth/me` | Own devices; `{id, name, email, role, tenantSlug}`. |

| Socket event | Customer payload |
|---|---|
| `workorder.created` | `u:` room only: `{id, number, status, version}` |
| `workorder.updated` | `{id, version, patch}`, with `patch` limited to allowed fields. When nothing remains (assignment, priority), still send `{id, version, patch:{}}` so the client's version-gap rule does not trigger refetch loops. |
| `workorder.assigned` | Not sent. The customer gets the empty `workorder.updated` above instead. |
| `workorder.status_changed` | `{id, from, to, version}`, never `reason`. |
| `workorder.quote_decided` | `{id, decision, version}`, no `via`. |
| `comment.created` | CUSTOMER visibility only: `{id, workOrderId, from, body, createdAt}` |
| `notification.created` | Never (staff only). |

**Tests:** a canary suite seeds forbidden values (assignee UUID, internal comment text, `diagnosisNote`) and string-searches every customer REST response and socket payload. Serializers are introduced in Slice 2 (REST) and Slice 4 (socket). The canary suite is exercised with the portal in Slice 8 and hardened in Slice 9.

### 9.13 Upload lifecycle (Slice 8)

| Stage | Rule |
|---|---|
| Presign validation | `{contentType, sizeBytes}`. Types: `image/jpeg`, `image/png`, `image/webp`; size 1 B-10 MiB (D18). Limits: 20 confirmed per order, 5 unconfirmed per user per order. The work order must not be closed. The server generates the key `{tenantId}/{workOrderId}/{uuid}`. |
| Presign | The row is inserted unconfirmed. The presigned PUT is valid for 5 min, with `Content-Type` signed. Signing is local, so it works even if storage is down. Presigned-POST size-range conditions are not relied on, because R2 support differs (check provider docs). Confirm is the enforcement point. |
| Confirm | By the uploader or Admin/Manager, in scope. (1) HEAD the object: a missing object gives `422 UPLOAD_NOT_FOUND`. (2) `ContentLength == sizeBytes` and at most 10 MiB, and stored `ContentType` equals the declared type and is allowed. (3) Range-GET the first 12 bytes and check magic bytes (JPEG, PNG, WEBP). (4) On any mismatch: delete the object and the row, `422 UPLOAD_INVALID`. (5) `updateMany WHERE confirmedAt IS NULL` sets `confirmedAt`; confirming twice is idempotent. |
| Cleanup | `maintenance/purge-uploads` every 15 min, per tenant. It selects rows with `confirmedAt IS NULL AND createdAt < now - 60 min` (`UPLOAD_UNCONFIRMED_TTL_MIN`, 200 per run), deletes the object first (deleting an absent key succeeds), then the row. This is an explicit exception to A5, because unconfirmed rows are never referenced by audit or notifications. |
| Download | Confirmed attachments only (unconfirmed -> 404). Signed GET with a 60 s TTL. The bucket is private with no public ACL, and CORS allows PUT from the web origin only. |
| Storage outage | HEAD or GET provider error at confirm -> `503 STORAGE_UNAVAILABLE`, row unchanged, the client may retry until the TTL. Failed upload -> the row stays unconfirmed and is purged. Purge provider error -> retries, then Sentry, and rows remain for the next run. |

**Tests (Slice 8):** a wrong type is rejected at presign; a text file labelled `image/jpeg` is rejected at confirm and its object deleted; an oversized file is rejected; an unconfirmed row is purged (TTL set to 0 in the test).

### 9.14 Notification status semantics

| Value | Meaning | Not |
|---|---|---|
| PENDING | The row committed with the claim, and nothing has been handed to Socket.IO yet. | |
| **SENT** | The `deliver` job's `emit` to `u:{t}:{recipientId}` returned without throwing (with the Redis adapter, "published to Redis"). It says nothing about whether any socket received it. | Not "confirmed received". |
| FAILED | 5 attempts exhausted because the emit or publish threw, or the job crashed. | Not "user offline". An offline recipient is SENT. |
| `readAt` | The only receipt-like signal (the user opened or read it). | |

The durable truth is the row. `GET /notifications` lists all of a recipient's rows regardless of status, and unread means `readAt IS NULL`. The socket emit is a live hint only, and the client refetches the inbox on connect and reconnect. Delivery-confirmed (client ack via `emitWithAck`) is not built, because an ack proves a socket got it, not a person. If added later it becomes a new status `DELIVERED`, with no retry on a missing ack. Retries are at-least-once and the client dedupes by id.

### 9.15 Seed script and tenant context

| Topic | Rule |
|---|---|
| Client | `prisma/seed.ts` builds the **same** extended Prisma client as the app, so seeding exercises the fail-closed extension. |
| Tenants | Created under `runAsSystem()`. `Tenant` is exempt from tenant injection by model name. The seed is on the `runAsSystem()` allow-list (4.1). |
| Tenant data | Everything else (users, customers, devices, orders, SLA rows, counter) runs inside `runInTenant(tenant.id, ...)`. |
| Idempotent | Upserts by `slug` and `(tenantId, email)`, so it is safe to re-run. |
| Validity | Uses the same zod schemas (so SLA rows respect 9.6), the same password hasher, and `computeDueAt` for historical orders. Each order's `version` and audit rows are consistent. |
| Safety | Refuses `NODE_ENV=production` unless `SEED_ALLOW_PRODUCTION_DEMO=true` (needed for the Slice 10 demo). Passwords come from `SEED_PASSWORD`. |
| Phasing | Slice 1: two tenants with a user in every role, SLA rows, counter. Slice 2: customers, devices, categories, orders. Slice 7: deterministic fixtures in `prisma/seed-fixtures.ts`, reused by the analytics and isolation tests. |

### 9.16 Failure behavior outside the happy paths

| Scenario | Behavior |
|---|---|
| Unhandled exception | `500 INTERNAL {code, requestId}`. No message, stack or SQL. Logged and sent to Sentry with tenantId/userId/requestId tags and no request bodies. |
| Validation | `400 VALIDATION_FAILED` with `issues:[{path, code}]`. Submitted values are never echoed. |
| Prisma errors | P2002 -> `409 CONFLICT`, P2003 -> `422 INVALID_REFERENCE`, P2025 -> `404 NOT_FOUND`. Everything else -> 500. Verify codes against the installed version (working rule 7). |
| Postgres down or pool exhausted | `503 SERVICE_UNAVAILABLE` plus `Retry-After`. `/health` is split into liveness (process) and readiness (DB + Redis). |
| Redis down | REST keeps working. A realtime publish failure after commit is logged and sent to Sentry, but never fails the request (the write committed, and clients recover via version gap or refetch). |
| Deadlock or write conflict (P2034) | Up to 3 retries with jitter for counter allocation and the SLA claim, otherwise 503. |
| Socket drops mid-mutation | Mutations are REST, so a socket drop never half-applies a write. If the HTTP response is lost after commit, the retry carries the old version -> `409 STALE_VERSION` -> refetch shows it applied. UI copy must say "this job changed", not "your change failed". Create has no version, so see D12. |
| Socket auth failure | Expired or invalid token -> `connect_error` with `TOKEN_EXPIRED` or `UNAUTHENTICATED`. The client refreshes once and reconnects, otherwise goes to login. Handlers never throw, and ack `{ok:false, code}`. Max 50 job-room subscriptions per socket. |
| Failed background job | Retries per section 7. Final failure -> Notification FAILED + audit `SLA_NOTIFICATION_FAILED` + Sentry. Bounded `removeOnFail` and `removeOnComplete` retention. Stalled or crashed jobs are redelivered and are safe via 9.5. |
| Claimed but never enqueued | `sla/sweep` every 5 min: for PENDING notifications older than 5 min with attempts < 5, enqueue `deliver_{id}`. Compare-and-set on status keeps it idempotent. |
| Storage outage | See 9.13. |
| Shutdown | `enableShutdownHooks`. Workers `close()` after active jobs finish. Sockets drain. |
| Logging | Structured JSON with `requestId`. Redacts Authorization, cookies, `password`, invite tokens and presigned URLs. |

### 9.17 Tenant timezone

| Effect | Rule |
|---|---|
| Storage and wire | Always UTC (ISO-8601). Timezone is never applied to stored data. |
| Display | The UI renders times in the tenant timezone for staff and customers. |
| Analytics windows | A date-only `from`/`to` (`YYYY-MM-DD`) means tenant-local midnight, converted to UTC. `to` is inclusive as a date, so it becomes the next local midnight, exclusive. Full ISO instants are used as given. DST days of 23 or 25 hours are handled by `AT TIME ZONE`. |
| SLA and notifications | **No effect.** SLA is wall-clock (A2), so `dueAt`, scanning and thresholds ignore timezone. |
| Validation | `PATCH /tenant` accepts only IANA names. Validate with `Intl.DateTimeFormat(undefined,{timeZone})` in try/catch, because an invalid name would otherwise crash analytics SQL later. |
| Changing it | No data rewrite. It only changes how future queries interpret date inputs. |

Slice 1 validates the field and Slice 7 applies it to analytics.

### 9.18 Slice mapping

Every slice number in this document maps to `02-SLICES.md` (P, 0-10, Final review). One error from v1 was fixed: risk 9 cited "Slice 7" for the presign/confirm test, and it is now Slice 8.

| Work | Slice |
|---|---|
| Tenant suspend/activate scripts, `PATCH /tenant` timezone validation, seed phase 1, REST suspension tests | 1 |
| `computeDueAt`, create path, device FK, SLA bounds (API and DB checks), REST serializers, seed phase 2 | 2 |
| QC contract and T8 guard tests | 3 |
| Socket revocation, `t:{id}:all` room, tenant-suspension socket test, customer socket serializers | 4 |
| Claim lock/race tests, `sla/sweep`, notification endpoints | 6 |
| Analytics formulas, timezone windows, seed fixtures | 7 |
| `PortalInvite`, activation endpoint, upload verification, `maintenance` queue and purge | 8 |
| Canary suite (customer data), generated isolation matrix | 9 |

**Features that fit no listed slice** (Slice 5 lists only auth pages, board, detail, comments and assignment UI), and the proposed placement (D19):
- The notification inbox UI (bell and list): Slice 6.
- The settings UI (users, categories, SLA, tenant): Slice 5.
- The staff work-order intake form: Slice 5.

**Smaller placement notes:**
- Slice 2's model list omits RepairCategory and TenantCounter (both Slice 2), RefreshSession (Slice 1), Notification (Slice 6), and Attachment and PortalInvite (Slice 8).
- The RLS stretch (D7) is not in Slice 9's scope list and stays optional.

**Proposed done-when additions for 02-SLICES.md:** Slice 3: the QC contract tests. Slice 4: the suspended-tenant socket disconnect. Slice 6: the lock/race test and the sweep.

---

## Amendments

### v1.1 (applied)
- D1-D9, D11 accepted as recommended. D10 changed (see 0.1).
- Slice 0: pin Prisma to 6.x (schema uses datasource url = env(...)); record real versions in LEDGER.
- Slice 1: CORS allowlist; CSRF protection for the refresh cookie (SameSite + Origin check).
- Slice 6: scanner skips orders whose event key already has an AuditLog claim, so overdue orders are not re-enqueued every minute (stuck claims recovered by `sweep`, section 7).
- Tenant extension does not cover nested include/relation filters; per-FK same-tenant tests. **Superseded and expanded by 9.9.**

### v1.2 (this revision)
- Merged the 18 gap-fill items (section 9) and applied corrections in place: D10 row repaired; A10 and T3/T4/T5/T9 clock effects point to 9.3; error contract extended; 4.1 guard loads tenant status and the `runAsSystem()` allow-list updated; endpoint list updated (invite activation, `/qc` contract, customer filters, snapshot analytics, split health); socket rooms gain `t:{tenantId}:all` and the payload column is explicitly the staff payload; the section 7 claim step defers to 9.5 and gains `sweep` and `maintenance` jobs; risk 9 slice number fixed.
- New decisions D12-D19 added to 0.1 (open, each with a recommendation).
- Schema delta listed in 2.3, not yet validated.
- Still open (not specified here, belongs to Slice 10): a deployment/operations section covering where this runs in production, how migrations and secrets are handled, and what is logged or alerted on (working rule 10).
