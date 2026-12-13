# RelayOps: LEDGER

Source of truth for what exists. Update after every slice. Keep it short.
Paste the updated version back into the Project files.

## Status
- Current slice: P (planning)
- Last commit: (none)
- Repo: (url)

## Stack versions actually installed
(fill in: node, next, nest, prisma, bullmq, socket.io, postgres, redis)

## Modules (API)
| Module | Path | Purpose | Status |
|--------|------|---------|--------|
| (example) auth | apps/api/src/auth | login, guards | done |

## Database models
| Model | Key fields | Tenant-scoped | Notes |
|-------|-----------|---------------|-------|
| (example) WorkOrder | id, tenantId, status, version, dueAt | yes | optimistic lock |

## Endpoints
| Method | Path | Roles | Notes |
|--------|------|-------|-------|

## Socket events
| Event | Direction | Payload | Room |
|-------|-----------|---------|------|

## Background jobs
| Queue/Job | Trigger | Idempotency key | Retries |
|-----------|---------|-----------------|---------|

## Frontend pages/components
| Route/Component | Purpose | Status |
|-----------------|---------|--------|

## Tests
| Suite | Covers | Passing |
|-------|--------|---------|

## Design decisions (1 line each, with why)
- (example) Optimistic locking over row locks: avoids blocking on a busy board.

## Known bugs / TODO
- (none)

## Next slice
- Slice: (name)
- First action: (exact)

---
## Entry format the chatbot must output at the end of each slice
Slice N complete.
- Files added/changed: (paths)
- New models/endpoints/events/jobs: (one line each)
- Decisions made: (one line each, with why)
- Tests added: (names)
- Known issues: (list)
- Next slice and first action: (exact)
Max 250 words. No code.
