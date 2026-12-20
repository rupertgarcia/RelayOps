# RelayOps: Prompt library

Copy, fill the <brackets>, paste into a NEW chat inside the Project.

See 03-PROCESS.md for the rules these prompts assume (scoped architecture
changes only, the slice autonomy boundary, fixed review cadence).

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
## 1b. Architecture gap-fill prompt (after Slice P, before Slice 0 — strongest model)

Read the current ARCHITECTURE.md, the updated 01-SPEC.md, and
00-PROJECT-INSTRUCTIONS.md (all attached). Do not rewrite sections that
already handle a topic correctly, and do not regenerate the document from
scratch. Add a dedicated section or table row, in the existing document's
own style, for every requirement below that ARCHITECTURE.md does not yet
address:

1. Version-check behavior on a newly created work order (no prior version
   to validate against).
2. Socket subscription revocation when a technician is reassigned off a job.
3. SLA pause-time accounting vs. priority-driven dueAt recalculation, defined
   together so they can't drift out of sync.
4. QC-recording endpoint fields aligned with the transition guard that
   depends on them.
5. SLA duplicate-claim path reading work-order state inside the same
   transaction that claims the event.
6. SLA threshold validation bounds (min/max minutes).
7. Precise, written formula for every analytics metric.
8. Tenant suspension invalidating existing REST sessions and open sockets
   immediately, not just blocking new logins.
9. Whether tenant scoping covers nested include/relation filters.
10. Device ownership validated against the specific customer on the same
    work order.
11. Full customer-invitation lifecycle (credential delivery, identity
    verification, activation, expired/reused invite handling).
12. An explicit customer-facing data contract per endpoint/event (which
    fields a customer must never receive).
13. Upload lifecycle: file validation, cleanup of unconfirmed uploads,
    verification of confirmed uploads against storage.
14. Notification "sent" semantics: pushed-to-socket vs. delivery-confirmed.
15. The seed script's relationship to the tenant-context mechanism.
16. General error handling outside the main REST/SLA happy paths.
17. Tenant timezone field's actual effect, if any, beyond display.
18. Confirm every slice number referenced anywhere in the document maps to
    02-SLICES.md. If a feature doesn't fit a listed slice, say so explicitly.

Where ARCHITECTURE.md is ambiguous or silent on one of these, write the
missing piece. Where it's already correct, write one line confirming that
and move on — don't pad the response restating what's already there.

End with a short changelog: sections added, sections left untouched, and
any of the 18 items that still need a decision from me before they can be
specified.

**Note (per 03-PROCESS.md Rule 1):** this broad-pass format is for the one
foundational gap-fill only. Any later change to ARCHITECTURE.md uses a
scoped patch instead — name the section, make the edit, done.

---
## 2. Slice start prompt (new chat for every slice)

Read LEDGER.md and ARCHITECTURE.md. We are doing Slice <N>: <name>
(see 02-SLICES.md for scope and "Done when").
Files I am attaching: <list only the files this slice touches>.

Step 1: list every file you will create or change, with one line each. For
any tooling or convention choice with no architectural consequence that is
easy to reverse later (file format, which config file holds what, a
library's minor version), just pick the sensible default and note it in
your file list — don't stop to ask. Only stop and wait for my "go" if a
choice is hard to reverse, has security or data-integrity consequences, or
would contradict something ARCHITECTURE.md already decided — and say which
of those it is.

Step 2 (after "go", or immediately if Step 1 raised nothing to decide):
output complete files with paths, in the order I should create them, then a
single shell script using heredocs that creates every one of those files in
one run, then the exact commands to run, then the tests.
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
