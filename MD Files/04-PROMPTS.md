# RelayOps: Prompt library

Copy, fill the <brackets>, paste into a NEW chat inside the Project.

---
## 1. Planning prompt (Slice P, strongest model, no code)

Read 01-SPEC.md. We are in the planning slice. Do not write application code.
Produce ARCHITECTURE.md containing:
1. Folder structure for a monorepo (apps/api NestJS, apps/web Next.js, packages/shared)
2. Full Prisma schema (all models, relations, indexes, tenantId strategy, version column)
3. State machine table: states, allowed transitions, who may trigger each, guard
   conditions, audit fields. Decide on CANCELLED/DECLINED handling.
4. Tenant-scoping strategy (where tenantId comes from, how it is enforced for
   REST, Socket.IO, and BullMQ jobs) and the trade-offs of the options you considered
5. Endpoint list (method, path, roles)
6. Socket.IO event list and room design
7. BullMQ job design including idempotency/dedupe keys
8. Top 8 risks and how the design addresses each
Be concise. Tables over prose. Flag every assumption and anything I should
decide myself. Output as one markdown file.

---
## 2. Slice start prompt (new chat for every slice)

Read LEDGER.md and ARCHITECTURE.md. We are doing Slice <N>: <name>
(see 02-SLICES.md for scope and "Done when").
Files I am attaching: <list only the files this slice touches>.
Step 1: list every file you will create or change, with one line each. Then stop
and wait for my "go".
Step 2 (after "go"): output complete files with paths, in the order I should
create them, then the exact commands to run, then the tests.
End with the LEDGER entry in the format from LEDGER.md.

---
## 3. Debug prompt

Slice <N>. Goal: <what should happen>. Actual: <what happens>.
Command run: <command>
Error (trimmed to the relevant lines):
<error>
Relevant file(s): <paste only these>
Give the root cause first (2 sentences), then the minimal fix as changed
functions only. If you need another file, ask for it by path.

---
## 4. Handoff prompt (end of a chat that is getting long)

Stop coding. Output the LEDGER entry for what is actually finished and working
(not what we planned), plus a list of any code you sent that I have not
confirmed running. No code. Max 250 words.

---
## 5. Review prompt (strongest model, after Slices 4, 6, and at the end)

Read ARCHITECTURE.md and the files I attach. Act as a skeptical senior
reviewer. Look only for: tenant leakage, missing auth/role checks, race
conditions, non-idempotent jobs, unvalidated input, error paths that leak data,
and missing tests for any of these. Output a prioritized table: severity, file,
problem, fix (changed lines only). Do not suggest new features.

---
## 6. Interview prep prompt (when the project is done)

Read 01-SPEC.md, ARCHITECTURE.md, and LEDGER.md. Ask me 10 hard interview
questions about the design decisions in this project, one at a time. After each
answer I give, critique it briefly and tell me what a stronger answer includes.

---
## 7. Resume bullets prompt (only after features are implemented AND tested)

Read LEDGER.md. Write 4 resume bullets for RelayOps. Only claim what the
ledger's Tests table shows as passing. Each bullet: action verb, what was
built, technology, and a measurable or verifiable detail where the ledger
supports it. Flag any claim you cannot support from the ledger.
