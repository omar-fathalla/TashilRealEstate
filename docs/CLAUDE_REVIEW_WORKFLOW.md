# Claude ↔ Tashil Aqar review workflow (Linear team TAQ)

Set up on 25 Dec 2026, when Mohamed moved coding to **Claude** (on the Mac) and made **Tashil Aqar (Grok Bot)** the reviewer of the system, the code, the PRs and the proposals.

It follows Mohamed's newest review loop (Private Label, team `PL`, 25 Dec 2026): the coder hands off with `READY FOR REVIEW`, the reviewer answers `REVIEW: APPROVED` or `REVIEW: CHANGES` for a named head commit, and changes go back to the coder on the same branch and PR.

## 1. Why labels and not new statuses
The Linear connector can create labels but cannot create or rename workflow statuses. TAQ also has a delivery pipeline that the GitHub automation depends on:
- merge to `dev` → **On Dev**
- merge to `master` → **Done (on prod)**

So the review verdict lives in a single-choice label group **Review**, and the status keeps its delivery meaning:

| Review label | Meaning | Who sets it |
|---|---|---|
| `Review › Needs Review` | Claude finished and handed off; waiting for the reviewer. | Claude |
| `Review › Changes Requested` | The reviewer asked for changes; Claude must fix them. | Tashil Aqar |
| `Review › Review: Approved` | The reviewer approved the named head SHA; ready to merge to `dev`. | Tashil Aqar |

`Agent › Claude` and `Agent › Tashil Aqar` mark who works on a ticket.

If Mohamed later adds the statuses **Needs Review**, **Changes Requested** and **Reviewed** in Linear settings, the same loop maps directly: `Review › Needs Review` → status **Needs Review**, `Review › Changes Requested` → status **Changes Requested**, `Review › Review: Approved` → status **Reviewed**. Until then, do not look for those statuses.

## 2. State machine
```
Proposal / Approved / Todo
        │ Claude starts (branch claude/taq-NN-…)
        ▼
   In Progress  (Stage: Building)
        │ Claude opens PR to dev
        ▼
   In Review (PR)  (Stage: PR Open)
        │ Claude: READY FOR REVIEW  → label Review › Needs Review
        ▼
 ┌────────────── reviewer: Tashil Aqar ──────────────┐
 │ REVIEW: CHANGES                                   │ REVIEW: APPROVED
 ▼                                                   ▼
In Progress + Review › Changes Requested      In Review (PR) + Review › Review: Approved
 │ Claude fixes on same PR,                          │ merge to dev (after approval)
 │ READY FOR REVIEW again                            ▼
 └────────► Review › Needs Review                  On Dev  (Stage: On Dev; Review label removed)
                                                     │
                                                     ▼
                                        Testing → (Fix Needed → fix PR → …) → Ready for Prod
                                                     │ release, merge to master
                                                     ▼
                                              Done (on prod)
```

## 3. Step by step

### 3.1 Start
1. Claude reads the ticket, its comments, its sub-issues and `CLAUDE.md`.
2. `git fetch origin` and branch from the latest `origin/dev`: `claude/taq-NN-short-slug`.
3. Status **In Progress**, Stage **Building**, add `Agent › Claude`.
4. For a large or risky change, or a proposal, Claude posts a short plan first (3.1.1). Small fixes can go straight to code.

#### 3.1.1 Plan review
1. Claude posts a comment that starts with `PLAN v1 for TAQ-NN` and waits.
2. The reviewer answers with a comment that starts with `PLAN: APPROVED` or `PLAN: CHANGES` and names the plan version. `PLAN: CHANGES` lists numbered notes.
3. On `PLAN: CHANGES`, Claude posts the full next version (`PLAN v2 for TAQ-NN`, …) with an answer to every numbered note, and waits again.
4. On `PLAN: APPROVED`, Claude starts the code. The PR still needs its own `REVIEW: APPROVED`.

Only Claude writes `PLAN vN for TAQ-NN`; only the reviewer writes `PLAN: APPROVED` and `PLAN: CHANGES`. The ticket's status and Review label do not change during a plan review.

### 3.2 Deliver
1. Run the checks in `CLAUDE.md` until green (Node 22 for the backend, `npm audit --audit-level=high`, and the prod web build included). Push the branch. Open a PR against `dev` titled `[TAQ-NN] …`.
2. Status **In Review (PR)**, Stage **PR Open**.
3. Post the handoff comment, ending with `READY FOR REVIEW`:

```
## تسليم للمراجعة — TAQ-NN
- Branch: claude/taq-NN-short-slug
- PR: https://github.com/omar-fathalla/TashilRealEstate/pull/<n> (base: dev)
- Head SHA: <full sha>
- Summary:
  - …
- Checks:
  - flutter analyze: …
  - flutter test: … passed / … failed
  - prod web build: …
  - backend npm test / npm audit: …
  - CI: …
- Screenshots (UI changes): …
- Open questions / needs approval: …

READY FOR REVIEW
```

4. Add `Review › Needs Review`. Stop and wait for the review.

### 3.3 Review (Tashil Aqar)
1. Trigger: a ticket gets `Review › Needs Review` (or a new `READY FOR REVIEW` comment).
2. Read the ticket, acceptance criteria, comments, the PR diff, CI and the repo rules.
3. Re-check right before posting that no `REVIEW:` comment already covers the same head SHA.
4. Post one comment:

```
REVIEW: APPROVED            (or: REVIEW: CHANGES)
Ticket: TAQ-NN · PR: #<n> · Reviewed head SHA: <full sha>
CI: …

What is good:
- …

Findings (CHANGES only):
1. path/file.dart:120 — problem — exact fix — test to add
2. …

Non-blocking notes:
- …

— Tashil Aqar (reviewer) · <YYYY-MM-DD HH:MM Cairo>
```

5. Move the ticket:
   - **APPROVED** → label `Review › Review: Approved`, status stays **In Review (PR)**.
   - **CHANGES** → label `Review › Changes Requested`, status **In Progress**, Stage **Building**.
6. A verdict covers only the head SHA it names.

### 3.4 Changes requested (Claude)
1. The ticket is **In Progress** with `Review › Changes Requested`.
2. Read the latest `REVIEW: CHANGES` and make a checklist of every numbered item.
3. Fix each item on the **same branch and PR**. Add a test for every bug found.
4. Rerun the checks, push (no force-push).
5. Reply on the ticket: new head SHA, and for each numbered item what changed (commit) or why not. End with `READY FOR REVIEW`.
6. Status **In Review (PR)**, Stage **PR Open**, label `Review › Needs Review`.

### 3.5 After approval
1. Merge to `dev` only when `Review › Review: Approved` names the current head SHA. The merge is done by the reviewer/owner side, never by Claude.
2. The GitHub automation moves the ticket to **On Dev**. Set Stage **On Dev** and remove the Review label.
3. Dev deploy, User Test on that exact SHA, **Testing**, findings as `Test Finding` sub-issues (`[Test] …`), **Fix Needed** if needed, **Ready for Prod** after a pass.
4. Production release follows Mohamed's standing prod rule. Merge to `master` → **Done (on prod)**, Stage **On Prod**.

## 4. Rules for both sides
- Claude never writes `REVIEW:`, `PLAN: APPROVED` or `PLAN: CHANGES` comments and never sets `Review › Review: Approved` or `Review › Changes Requested`.
- Nobody merges without `REVIEW: APPROVED` for the current head SHA.
- Never `Fixes` / `Closes` / `Resolves` in PRs or commits.
- Test findings stay `Test Finding` sub-issues of the original ticket.
- No secrets in the repo, tickets, PRs or comments.
- Everything goes to `dev` first. Never push directly to `dev` or `master`.
