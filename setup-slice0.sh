#!/usr/bin/env bash
set -euo pipefail

mkdir -p \
  .github/workflows \
  packages/shared/src \
  apps/api/prisma \
  apps/api/scripts \
  apps/api/src/config \
  apps/api/src/health \
  apps/api/test/e2e \
  apps/web/src/app

# ---------------------------------------------------------------- root

cat > package.json <<'RELAYOPS_EOF'
{
  "name": "relayops",
  "private": true,
  "version": "0.0.0",
  "packageManager": "pnpm@9.15.4",
  "engines": { "node": ">=20.11" },
  "scripts": {
    "dev": "pnpm --filter @relayops/shared build && pnpm --parallel --filter @relayops/shared --filter @relayops/api --filter @relayops/web dev",
    "build": "pnpm -r build",
    "lint": "eslint .",
    "test": "pnpm --filter @relayops/shared build && pnpm -r --workspace-concurrency=1 test",
    "format": "prettier --write .",
    "format:check": "prettier --check .",
    "prisma:validate": "pnpm --filter @relayops/api prisma:validate",
    "infra:up": "docker compose up -d --wait",
    "infra:down": "docker compose down"
  },
  "devDependencies": {
    "@eslint/js": "^9.17.0",
    "eslint": "^9.17.0",
    "eslint-config-prettier": "^10.0.0",
    "globals": "^15.14.0",
    "prettier": "^3.4.2",
    "typescript-eslint": "^8.19.0"
  }
}
RELAYOPS_EOF

cat > pnpm-workspace.yaml <<'RELAYOPS_EOF'
packages:
  - 'apps/*'
  - 'packages/*'
RELAYOPS_EOF

cat > .nvmrc <<'RELAYOPS_EOF'
22
RELAYOPS_EOF

cat > .gitignore <<'RELAYOPS_EOF'
node_modules
dist
.next
coverage
*.tsbuildinfo
next-env.d.ts
.DS_Store
.env
.env.*
!.env.example
RELAYOPS_EOF

cat > .editorconfig <<'RELAYOPS_EOF'
root = true

[*]
charset = utf-8
end_of_line = lf
indent_style = space
indent_size = 2
insert_final_newline = true
trim_trailing_whitespace = true
RELAYOPS_EOF

cat > .prettierrc.json <<'RELAYOPS_EOF'
{
  "singleQuote": true,
  "trailingComma": "all",
  "printWidth": 100
}
RELAYOPS_EOF

cat > .prettierignore <<'RELAYOPS_EOF'
node_modules
dist
.next
coverage
pnpm-lock.yaml
next-env.d.ts
apps/api/prisma/migrations
RELAYOPS_EOF

cat > eslint.config.mjs <<'RELAYOPS_EOF'
import js from '@eslint/js';
import globals from 'globals';
import prettier from 'eslint-config-prettier';
import tseslint from 'typescript-eslint';

export default tseslint.config(
  {
    ignores: [
      '**/dist/**',
      '**/.next/**',
      '**/node_modules/**',
      '**/coverage/**',
      '**/next-env.d.ts',
      '**/*.config.js',
      '**/*.config.mjs',
      'apps/api/scripts/**',
    ],
  },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    languageOptions: { globals: { ...globals.node } },
    rules: {
      '@typescript-eslint/no-unused-vars': ['error', { argsIgnorePattern: '^_' }],
    },
  },
  {
    files: ['apps/web/**/*.{ts,tsx}'],
    languageOptions: { globals: { ...globals.browser } },
  },
  {
    files: ['**/*.spec.ts', '**/*.spec.tsx', '**/*.e2e-spec.ts'],
    languageOptions: { globals: { ...globals.jest } },
  },
  prettier,
);
RELAYOPS_EOF

cat > tsconfig.base.json <<'RELAYOPS_EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "lib": ["ES2022"],
    "module": "commonjs",
    "moduleResolution": "node",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "forceConsistentCasingInFileNames": true,
    "resolveJsonModule": true,
    "declaration": true,
    "sourceMap": true
  }
}
RELAYOPS_EOF

cat > docker-compose.yml <<'RELAYOPS_EOF'
services:
  postgres:
    image: postgres:16-alpine
    container_name: relayops-postgres
    environment:
      POSTGRES_USER: relayops
      POSTGRES_PASSWORD: relayops_dev
      POSTGRES_DB: relayops
    ports:
      - '127.0.0.1:5432:5432'
    volumes:
      - relayops_pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ['CMD-SHELL', 'pg_isready -U relayops -d relayops']
      interval: 5s
      timeout: 5s
      retries: 10

  redis:
    image: redis:7-alpine
    container_name: relayops-redis
    command: ['redis-server', '--appendonly', 'yes', '--maxmemory-policy', 'noeviction']
    ports:
      - '127.0.0.1:6379:6379'
    volumes:
      - relayops_redisdata:/data
    healthcheck:
      test: ['CMD', 'redis-cli', 'ping']
      interval: 5s
      timeout: 3s
      retries: 10

volumes:
  relayops_pgdata:
  relayops_redisdata:
RELAYOPS_EOF

cat > .env.example <<'RELAYOPS_EOF'
NODE_ENV=development
PORT=4000
DATABASE_URL=postgresql://relayops:relayops_dev@localhost:5432/relayops?schema=public
REDIS_URL=redis://localhost:6379
CORS_ORIGINS=http://localhost:3000

# Used from Slice 5. Next.js reads apps/web/.env.local, not this file.
NEXT_PUBLIC_API_URL=http://localhost:4000/api/v1
RELAYOPS_EOF

cat > README.md <<'RELAYOPS_EOF'
# RelayOps

Real-time, multi-tenant service operations platform. The full README is written in Slice 10.

## Dev setup

    corepack enable
    pnpm install
    cp .env.example .env
    pnpm infra:up
    pnpm dev

- API: http://localhost:4000/api/v1/health/live
- Web: http://localhost:3000

## Checks

    pnpm lint && pnpm prisma:validate && pnpm test && pnpm build
RELAYOPS_EOF

cat > .github/workflows/ci.yml <<'RELAYOPS_EOF'
name: CI

on:
  push:
    branches: [main]
  pull_request:

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true

jobs:
  verify:
    runs-on: ubuntu-latest
    timeout-minutes: 15

    # Idle until Slice 1 (no code uses them yet). Present now so the CI shape does not change later.
    services:
      postgres:
        image: postgres:16-alpine
        env:
          POSTGRES_USER: relayops
          POSTGRES_PASSWORD: relayops_ci
          POSTGRES_DB: relayops_test
        ports:
          - 5432:5432
        options: >-
          --health-cmd "pg_isready -U relayops -d relayops_test"
          --health-interval 5s
          --health-timeout 5s
          --health-retries 10
      redis:
        image: redis:7-alpine
        ports:
          - 6379:6379
        options: >-
          --health-cmd "redis-cli ping"
          --health-interval 5s
          --health-timeout 3s
          --health-retries 10

    env:
      DATABASE_URL: postgresql://relayops:relayops_ci@localhost:5432/relayops_test?schema=public
      REDIS_URL: redis://localhost:6379
      CORS_ORIGINS: http://localhost:3000

    steps:
      - uses: actions/checkout@v4

      - uses: pnpm/action-setup@v4

      - uses: actions/setup-node@v4
        with:
          node-version-file: .nvmrc
          cache: pnpm

      - name: Install
        run: pnpm install --frozen-lockfile

      - name: Format check
        run: pnpm format:check

      - name: Lint
        run: pnpm lint

      - name: Validate Prisma schema
        run: pnpm prisma:validate

      - name: Test
        run: pnpm test

      - name: Build
        run: pnpm build
RELAYOPS_EOF

# ---------------------------------------------------------------- packages/shared

cat > packages/shared/package.json <<'RELAYOPS_EOF'
{
  "name": "@relayops/shared",
  "version": "0.0.0",
  "private": true,
  "main": "dist/index.js",
  "types": "dist/index.d.ts",
  "scripts": {
    "build": "tsc -p tsconfig.build.json",
    "dev": "tsc -p tsconfig.build.json --watch --preserveWatchOutput",
    "test": "jest"
  },
  "devDependencies": {
    "@types/jest": "^29.5.14",
    "@types/node": "^22.10.0",
    "jest": "^29.7.0",
    "ts-jest": "^29.2.5",
    "typescript": "^5.7.2"
  }
}
RELAYOPS_EOF

cat > packages/shared/tsconfig.json <<'RELAYOPS_EOF'
{
  "extends": "../../tsconfig.base.json",
  "compilerOptions": {
    "rootDir": "src",
    "outDir": "dist"
  },
  "include": ["src"]
}
RELAYOPS_EOF

cat > packages/shared/tsconfig.build.json <<'RELAYOPS_EOF'
{
  "extends": "./tsconfig.json",
  "exclude": ["src/**/*.spec.ts", "dist", "node_modules"]
}
RELAYOPS_EOF

cat > packages/shared/jest.config.js <<'RELAYOPS_EOF'
module.exports = {
  rootDir: 'src',
  testEnvironment: 'node',
  testRegex: '.*\\.spec\\.ts$',
  moduleFileExtensions: ['js', 'json', 'ts'],
  transform: {
    '^.+\\.ts$': ['ts-jest', { tsconfig: '<rootDir>/../tsconfig.json' }],
  },
};
RELAYOPS_EOF

cat > packages/shared/src/roles.ts <<'RELAYOPS_EOF'
export const Role = {
  ADMIN: 'ADMIN',
  MANAGER: 'MANAGER',
  TECHNICIAN: 'TECHNICIAN',
  CUSTOMER: 'CUSTOMER',
} as const;

export type Role = (typeof Role)[keyof typeof Role];

export const ROLES: readonly Role[] = Object.values(Role);

export function isRole(value: unknown): value is Role {
  return typeof value === 'string' && (ROLES as readonly string[]).includes(value);
}
RELAYOPS_EOF

cat > packages/shared/src/index.ts <<'RELAYOPS_EOF'
export * from './roles';
RELAYOPS_EOF

cat > packages/shared/src/roles.spec.ts <<'RELAYOPS_EOF'
import { ROLES, Role, isRole } from './roles';

describe('roles', () => {
  it('defines exactly the four spec roles', () => {
    expect([...ROLES].sort()).toEqual(['ADMIN', 'CUSTOMER', 'MANAGER', 'TECHNICIAN']);
  });

  it('isRole accepts known roles and rejects everything else', () => {
    expect(isRole(Role.MANAGER)).toBe(true);
    expect(isRole('FRONT_DESK')).toBe(false);
    expect(isRole('manager')).toBe(false);
    expect(isRole(undefined)).toBe(false);
  });
});
RELAYOPS_EOF

# ---------------------------------------------------------------- apps/api

cat > apps/api/package.json <<'RELAYOPS_EOF'
{
  "name": "@relayops/api",
  "version": "0.0.0",
  "private": true,
  "scripts": {
    "dev": "nest start --watch",
    "build": "nest build",
    "start": "node dist/main",
    "test": "jest && jest --config test/jest-e2e.json",
    "test:unit": "jest",
    "test:e2e": "jest --config test/jest-e2e.json",
    "prisma:validate": "node scripts/prisma-validate.js"
  },
  "dependencies": {
    "@nestjs/common": "^11.0.0",
    "@nestjs/core": "^11.0.0",
    "@nestjs/platform-express": "^11.0.0",
    "@relayops/shared": "workspace:*",
    "dotenv": "^16.4.7",
    "reflect-metadata": "^0.2.2",
    "rxjs": "^7.8.1",
    "zod": "^3.24.1"
  },
  "devDependencies": {
    "@nestjs/cli": "^11.0.0",
    "@nestjs/schematics": "^11.0.0",
    "@nestjs/testing": "^11.0.0",
    "@types/express": "^5.0.0",
    "@types/jest": "^29.5.14",
    "@types/node": "^22.10.0",
    "@types/supertest": "^6.0.2",
    "jest": "^29.7.0",
    "prisma": "^6.19.0",
    "supertest": "^7.0.0",
    "ts-jest": "^29.2.5",
    "typescript": "^5.7.2"
  }
}
RELAYOPS_EOF

cat > apps/api/nest-cli.json <<'RELAYOPS_EOF'
{
  "$schema": "https://json.schemastore.org/nest-cli",
  "collection": "@nestjs/schematics",
  "sourceRoot": "src",
  "compilerOptions": {
    "deleteOutDir": true
  }
}
RELAYOPS_EOF

cat > apps/api/tsconfig.json <<'RELAYOPS_EOF'
{
  "extends": "../../tsconfig.base.json",
  "compilerOptions": {
    "outDir": "./dist",
    "emitDecoratorMetadata": true,
    "experimentalDecorators": true,
    "incremental": true,
    "removeComments": true
  }
}
RELAYOPS_EOF

cat > apps/api/tsconfig.build.json <<'RELAYOPS_EOF'
{
  "extends": "./tsconfig.json",
  "exclude": ["node_modules", "dist", "test", "**/*.spec.ts"]
}
RELAYOPS_EOF

cat > apps/api/jest.config.js <<'RELAYOPS_EOF'
module.exports = {
  rootDir: 'src',
  testEnvironment: 'node',
  testRegex: '.*\\.spec\\.ts$',
  moduleFileExtensions: ['js', 'json', 'ts'],
  transform: {
    '^.+\\.ts$': ['ts-jest', { tsconfig: '<rootDir>/../tsconfig.json' }],
  },
};
RELAYOPS_EOF

cat > apps/api/test/jest-e2e.json <<'RELAYOPS_EOF'
{
  "rootDir": "..",
  "testEnvironment": "node",
  "testRegex": "test/e2e/.*\\.e2e-spec\\.ts$",
  "moduleFileExtensions": ["js", "json", "ts"],
  "transform": {
    "^.+\\.ts$": ["ts-jest", { "tsconfig": "<rootDir>/tsconfig.json" }]
  }
}
RELAYOPS_EOF

cat > apps/api/scripts/prisma-validate.js <<'RELAYOPS_EOF'
// `prisma validate` only needs DATABASE_URL to exist (it never connects), so a dummy value
// keeps local and CI runs identical and independent of any .env file.
const { spawnSync } = require('node:child_process');

process.env.DATABASE_URL ||= 'postgresql://validate:validate@localhost:5432/validate?schema=public';
process.env.CHECKPOINT_DISABLE ||= '1';

const result = spawnSync('pnpm exec prisma validate --schema prisma/schema.prisma', {
  stdio: 'inherit',
  shell: true,
  env: process.env,
});

process.exit(result.status === null ? 1 : result.status);
RELAYOPS_EOF

cat > apps/api/prisma/schema.prisma <<'RELAYOPS_EOF'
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

  tenant           Tenant           @relation(fields: [tenantId], references: [id])
  refreshSessions  RefreshSession[]
  customerProfile  Customer?
  createdOrders    WorkOrder[]      @relation("WorkOrderCreator")
  assignedOrders   WorkOrder[]      @relation("WorkOrderAssignee")
  qcRecordedOrders WorkOrder[]      @relation("WorkOrderQcBy")
  comments         Comment[]
  attachments      Attachment[]
  auditActions     AuditLog[]
  notifications    Notification[]
  invitesCreated   PortalInvite[]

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
RELAYOPS_EOF

cat > apps/api/src/config/env.ts <<'RELAYOPS_EOF'
import { z } from 'zod';

const postgresUrl = z
  .string()
  .refine((v) => /^postgres(ql)?:\/\//.test(v), 'must be a postgres:// or postgresql:// URL');

const redisUrl = z
  .string()
  .refine((v) => /^rediss?:\/\//.test(v), 'must be a redis:// or rediss:// URL');

const originList = z.string().transform((raw, ctx) => {
  const origins: string[] = [];
  for (const part of raw.split(',')) {
    const value = part.trim();
    if (!value) continue;
    try {
      if (value === '*') throw new Error('wildcard');
      origins.push(new URL(value).origin);
    } catch {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: 'must be a comma-separated list of explicit origins (no wildcard)',
      });
      return z.NEVER;
    }
  }
  if (origins.length === 0) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'at least one origin is required' });
    return z.NEVER;
  }
  return origins;
});

const envSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().int().min(1).max(65535).default(4000),
  DATABASE_URL: postgresUrl,
  REDIS_URL: redisUrl,
  CORS_ORIGINS: originList,
});

export type Env = z.infer<typeof envSchema>;

/** Throws one Error listing the offending variable names. Values are never echoed. */
export function parseEnv(source: Record<string, string | undefined>): Env {
  const result = envSchema.safeParse(source);
  if (!result.success) {
    const details = result.error.issues
      .map((issue) => `${issue.path.join('.') || '(root)'}: ${issue.message}`)
      .join('; ');
    throw new Error(`Invalid environment configuration: ${details}`);
  }
  return result.data;
}

export function loadEnv(): Env {
  return parseEnv(process.env);
}
RELAYOPS_EOF

cat > apps/api/src/config/env.spec.ts <<'RELAYOPS_EOF'
import { parseEnv } from './env';

const valid = {
  DATABASE_URL: 'postgresql://u:p@localhost:5432/db?schema=public',
  REDIS_URL: 'redis://localhost:6379',
  CORS_ORIGINS: 'http://localhost:3000, https://app.example.com/',
};

describe('parseEnv', () => {
  it('parses a valid environment and applies defaults', () => {
    const env = parseEnv(valid);
    expect(env.NODE_ENV).toBe('development');
    expect(env.PORT).toBe(4000);
    expect(env.CORS_ORIGINS).toEqual(['http://localhost:3000', 'https://app.example.com']);
  });

  it('coerces PORT from a string', () => {
    expect(parseEnv({ ...valid, PORT: '5001' }).PORT).toBe(5001);
  });

  it('fails fast when DATABASE_URL is missing', () => {
    const { DATABASE_URL: _omitted, ...rest } = valid;
    expect(() => parseEnv(rest)).toThrow(/DATABASE_URL/);
  });

  it('rejects a wildcard CORS origin', () => {
    expect(() => parseEnv({ ...valid, CORS_ORIGINS: '*' })).toThrow(/CORS_ORIGINS/);
  });

  it('does not echo secret values in the error', () => {
    expect(() => parseEnv({ ...valid, DATABASE_URL: 'mysql://user:supersecret@h/db' })).toThrow(
      expect.objectContaining({ message: expect.not.stringContaining('supersecret') }),
    );
  });
});
RELAYOPS_EOF

cat > apps/api/src/app.setup.ts <<'RELAYOPS_EOF'
import type { INestApplication } from '@nestjs/common';

export const API_PREFIX = 'api/v1';

/** Shared by main.ts and the e2e tests so both run the same HTTP configuration. */
export function configureApp(app: INestApplication, options: { corsOrigins: string[] }): void {
  app.setGlobalPrefix(API_PREFIX);
  app.enableCors({ origin: options.corsOrigins, credentials: true });
}
RELAYOPS_EOF

cat > apps/api/src/health/health.controller.ts <<'RELAYOPS_EOF'
import { Controller, Get } from '@nestjs/common';

@Controller('health')
export class HealthController {
  /** Liveness only: the process is up. Readiness (DB + Redis) arrives in Slice 1. */
  @Get('live')
  live(): { status: 'ok' } {
    return { status: 'ok' };
  }
}
RELAYOPS_EOF

cat > apps/api/src/health/health.module.ts <<'RELAYOPS_EOF'
import { Module } from '@nestjs/common';
import { HealthController } from './health.controller';

@Module({ controllers: [HealthController] })
export class HealthModule {}
RELAYOPS_EOF

cat > apps/api/src/health/health.controller.spec.ts <<'RELAYOPS_EOF'
import { HealthController } from './health.controller';

describe('HealthController', () => {
  it('reports liveness', () => {
    expect(new HealthController().live()).toEqual({ status: 'ok' });
  });
});
RELAYOPS_EOF

cat > apps/api/src/app.module.ts <<'RELAYOPS_EOF'
import { Module } from '@nestjs/common';
import { HealthModule } from './health/health.module';

@Module({ imports: [HealthModule] })
export class AppModule {}
RELAYOPS_EOF

cat > apps/api/src/main.ts <<'RELAYOPS_EOF'
import { resolve } from 'node:path';
import { Logger } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { config as loadDotenv } from 'dotenv';
import { AppModule } from './app.module';
import { configureApp } from './app.setup';
import { loadEnv } from './config/env';

async function bootstrap(): Promise<void> {
  // dist/main.js -> repo root. dotenv never overrides variables already set (CI, production).
  loadDotenv({ path: resolve(__dirname, '../../../.env') });
  const env = loadEnv();

  const app = await NestFactory.create(AppModule);
  configureApp(app, { corsOrigins: env.CORS_ORIGINS });
  app.enableShutdownHooks();

  await app.listen(env.PORT);
  new Logger('Bootstrap').log(`API listening on port ${env.PORT}`);
}

bootstrap().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : error);
  process.exit(1);
});
RELAYOPS_EOF

cat > apps/api/src/workspace-link.spec.ts <<'RELAYOPS_EOF'
import { Role } from '@relayops/shared';

describe('workspace link', () => {
  it('resolves @relayops/shared from the API through the pnpm workspace', () => {
    expect(Role.ADMIN).toBe('ADMIN');
  });
});
RELAYOPS_EOF

cat > apps/api/test/e2e/health.e2e-spec.ts <<'RELAYOPS_EOF'
import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../../src/app.module';
import { configureApp } from '../../src/app.setup';

describe('Health and HTTP setup (e2e)', () => {
  let app: INestApplication;

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app, { corsOrigins: ['http://localhost:3000'] });
    await app.init();
  });

  afterAll(async () => {
    await app.close();
  });

  it('GET /api/v1/health/live returns ok', async () => {
    const res = await request(app.getHttpServer()).get('/api/v1/health/live').expect(200);
    expect(res.body).toEqual({ status: 'ok' });
  });

  it('is not served without the /api/v1 prefix', async () => {
    await request(app.getHttpServer()).get('/health/live').expect(404);
  });

  it('sends CORS headers to an allow-listed origin', async () => {
    const res = await request(app.getHttpServer())
      .get('/api/v1/health/live')
      .set('Origin', 'http://localhost:3000');
    expect(res.headers['access-control-allow-origin']).toBe('http://localhost:3000');
  });

  it('sends no CORS allow header to any other origin', async () => {
    const res = await request(app.getHttpServer())
      .get('/api/v1/health/live')
      .set('Origin', 'http://evil.example');
    expect(res.headers['access-control-allow-origin']).toBeUndefined();
  });
});
RELAYOPS_EOF

# ---------------------------------------------------------------- apps/web

cat > apps/web/package.json <<'RELAYOPS_EOF'
{
  "name": "@relayops/web",
  "version": "0.0.0",
  "private": true,
  "scripts": {
    "dev": "next dev -p 3000",
    "build": "next build",
    "start": "next start -p 3000",
    "test": "jest"
  },
  "dependencies": {
    "@relayops/shared": "workspace:*",
    "next": "^15.1.0",
    "react": "^19.0.0",
    "react-dom": "^19.0.0"
  },
  "devDependencies": {
    "@tailwindcss/postcss": "^4.0.0",
    "@testing-library/dom": "^10.4.0",
    "@testing-library/react": "^16.1.0",
    "@types/jest": "^29.5.14",
    "@types/node": "^22.10.0",
    "@types/react": "^19.0.0",
    "@types/react-dom": "^19.0.0",
    "jest": "^29.7.0",
    "jest-environment-jsdom": "^29.7.0",
    "postcss": "^8.4.49",
    "tailwindcss": "^4.0.0",
    "typescript": "^5.7.2"
  }
}
RELAYOPS_EOF

cat > apps/web/tsconfig.json <<'RELAYOPS_EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "lib": ["dom", "dom.iterable", "esnext"],
    "allowJs": false,
    "skipLibCheck": true,
    "strict": true,
    "noEmit": true,
    "esModuleInterop": true,
    "module": "esnext",
    "moduleResolution": "bundler",
    "resolveJsonModule": true,
    "isolatedModules": true,
    "jsx": "preserve",
    "incremental": true,
    "plugins": [{ "name": "next" }],
    "paths": { "@/*": ["./src/*"] }
  },
  "include": ["next-env.d.ts", "**/*.ts", "**/*.tsx", ".next/types/**/*.ts"],
  "exclude": ["node_modules"]
}
RELAYOPS_EOF

cat > apps/web/next.config.ts <<'RELAYOPS_EOF'
import type { NextConfig } from 'next';

const nextConfig: NextConfig = {
  reactStrictMode: true,
};

export default nextConfig;
RELAYOPS_EOF

cat > apps/web/postcss.config.mjs <<'RELAYOPS_EOF'
const config = {
  plugins: {
    '@tailwindcss/postcss': {},
  },
};

export default config;
RELAYOPS_EOF

cat > apps/web/jest.config.js <<'RELAYOPS_EOF'
const nextJest = require('next/jest');

const createJestConfig = nextJest({ dir: './' });

module.exports = createJestConfig({
  testEnvironment: 'jsdom',
  testPathIgnorePatterns: ['<rootDir>/.next/', '<rootDir>/node_modules/'],
});
RELAYOPS_EOF

cat > apps/web/src/app/globals.css <<'RELAYOPS_EOF'
@import 'tailwindcss';
RELAYOPS_EOF

cat > apps/web/src/app/layout.tsx <<'RELAYOPS_EOF'
import type { Metadata } from 'next';
import type { ReactNode } from 'react';
import './globals.css';

export const metadata: Metadata = {
  title: 'RelayOps',
  description: 'Real-time service operations platform',
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <body className="min-h-screen bg-white text-neutral-900 antialiased">{children}</body>
    </html>
  );
}
RELAYOPS_EOF

cat > apps/web/src/app/page.tsx <<'RELAYOPS_EOF'
import { ROLES } from '@relayops/shared';

export default function Home() {
  return (
    <main className="mx-auto max-w-2xl p-8">
      <h1 className="text-3xl font-semibold">RelayOps</h1>
      <p className="mt-2 text-sm text-neutral-600">
        Slice 0 scaffold. Roles imported from @relayops/shared:
      </p>
      <ul className="mt-4 list-disc pl-6">
        {ROLES.map((role) => (
          <li key={role}>{role}</li>
        ))}
      </ul>
    </main>
  );
}
RELAYOPS_EOF

cat > apps/web/src/app/page.spec.tsx <<'RELAYOPS_EOF'
import { render, screen } from '@testing-library/react';
import { ROLES } from '@relayops/shared';
import Home from './page';

describe('Home page', () => {
  it('renders the product name and one entry per shared role', () => {
    render(<Home />);
    expect(screen.getByRole('heading', { name: 'RelayOps' })).toBeTruthy();
    expect(screen.getAllByRole('listitem')).toHaveLength(ROLES.length);
  });
});
RELAYOPS_EOF

echo "Slice 0: 47 files created. Next: corepack enable && pnpm install && pnpm format"