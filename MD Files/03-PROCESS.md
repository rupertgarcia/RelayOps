# RelayOps: Process notes (how we keep this from spiraling)

## Where we are, honestly

ARCHITECTURE.md (v1.2) has been through two independent audits plus line-level
review. That process found and fixed real issues: a tenant-data leak in the
realtime payload, a decision that cited its own justification backwards, two
tables disagreeing on who can change priority, a phantom slice reference, a
genuine SLA-transaction race condition, a socket-access-after-reassignment
gap, a tenant-suspension bypass, and a field-type bug in the fix for the race
condition itself. That is the review process working as intended on the parts
of this project that are actually hard to get right. It is not evidence the
project is unstable — it is evidence those bugs would otherwise have shipped.

**Rule 0: we do not regenerate ARCHITECTURE.md from scratch.** The validated
fixes stay. Everything below governs what happens from here on, not a redo of
what already happened.

## Rule 1: architecture changes are scoped patches, never whole-document regens

Any future change to ARCHITECTURE.md names the exact section it touches and
why, and edits only that section. A broad "fix everything at once" pass
(like the 18-item gap-fill) is what introduced the one new bug we found in
it (9.5's field mismatch) — touching many things in one pass makes it harder
to verify each one in isolation. One section, one reason, one edit.

## Rule 2: "good enough" has a defined stopping point

Architecture is done, for a given pass, when: no section contradicts another,
every assumption (A#) and decision (D#) is either accepted or explicitly left
open with a recommendation, and every known gap has a slice assigned to it.
This does **not** mean zero remaining judgment calls — ordinary implementation
decisions get made during the slice that needs them and logged in LEDGER.md,
not resolved in advance by over-specifying the architecture.

## Rule 3: slice chats get a documented autonomy boundary

A slice chat decides on its own, without stopping to ask, anything that is:
- a convention or tooling choice (file format, which config file holds what,
  a library's minor version), and
- easy to reverse later.

It just makes the call and logs it in LEDGER.md's Design decisions or Known
bugs/TODO.

A slice chat **must** stop and ask when the choice:
- is hard to reverse once code is built on top of it (schema shape, auth
  model, anything touching tenant isolation or the data model),
- has security or data-integrity consequences, or
- would contradict something ARCHITECTURE.md already decided.

This is why some of Slice 0's four questions were worth asking (Prisma in
Slice 0 changes what gets validated and when) and others could have been
made unilaterally (Tailwind version, deferring shadcn/ui init) — Prompt 2
now draws that line explicitly instead of leaving it to judgment each time.

## Rule 4: every slice ships one creation script

Per the updated Prompt 2 in 04-PROMPTS.md: every slice outputs a single shell
script (heredocs) that creates every file it touches in one run, in addition
to showing the files individually for review. One paste, one run, instead of
creating files one at a time by hand.

## Rule 5: review cadence stays fixed, not ad hoc

Keep Prompt 5 review passes exactly where 02-SLICES.md already puts them
(after Slice 4, after Slice 6, at the end). If something feels off mid-slice,
use the narrow Debug prompt (Prompt 3) on just that issue, not a full review
pass. Reviewing everything, repeatedly, is what made the last stretch feel
unbounded — a fixed, sparse review cadence is the deliberate trade-off that
keeps thoroughness without turning it into an open-ended audit loop.
