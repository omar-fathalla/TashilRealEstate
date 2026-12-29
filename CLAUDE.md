# Tashil Aqar — instructions for Claude (coding agent)

Tashil Aqar (تسهيل عقار) is a UAE + Egypt PropTech product by Switch Point.
Repo: `omar-fathalla/TashilRealEstate` (**public**, never make it private).

**Roles (from 25 Dec 2026):**
- **Claude** writes the code on this Mac (`/Users/fathalla/Development/projects/TashilRealEstate`).
- **Tashil Aqar (Grok Bot)** reviews the system, the code, the PRs and the proposals, and moves the Linear tickets.
- **Mohamed** is the owner. He decides product questions and anything on production.

The full review handshake is in **`docs/CLAUDE_REVIEW_WORKFLOW.md`**. Read it before your first ticket.
Product and design rules are in `AGENTS.md`, and the ticket rules are in `.cursor/rules/linear-ticket-workflow.mdc`.

## Language
- Code, comments, commit messages, PR titles and descriptions: **English**.
- Linear comments and anything Mohamed reads: **Egyptian Arabic**. Technical terms, file names, commands and the protocol keywords below stay in English.
- The protocol keywords (`READY FOR REVIEW`, `REVIEW: APPROVED`, `REVIEW: CHANGES`, `PLAN v1 for TAQ-NN`, `PLAN: APPROVED`, `PLAN: CHANGES`, `TASK FOR CLAUDE:`) are written exactly as shown, in English, at the start of a line.

## Architecture
| Part | Where | Notes |
|---|---|---|
| Flutter app (Android, iOS, Web) | `frontend/` | Flutter 3.50.1. Trilingual AR / EN / HI, Arabic RTL. Material Design 3 (`MATERIAL_DESIGN_3_STANDARDS.md`). Android flavors: `dev` (`com.tashil.aqar.dev`) and `prod` (`ae.tashilaqar.app`). |
| Backend | `backend/` | Node 22 Cloud Functions, Gemini gateway (`gemini_gateway.js`), roles, leases, payments. |
| Data & rules | `firestore.rules`, `storage.rules`, `firestore.indexes.json` | |
| CI | `.github/workflows/ci.yml` | Runs on every PR into `dev` or `master`. |
| Docs | `docs/` | `DEV_ENVIRONMENT.md`, `LOCAL_DEVELOPMENT.md`, `SECURITY_SETUP.md`. |

## Environments (always pass `--project`)
| Alias | Project id | Use |
|---|---|---|
| `default` | `demo-tashil-dev` | Emulators only. |
| `dev` | `tashil-aqar-dev` | Dev deploys and testing. |
| `prod` | `tashil-proptech-os` | Production. |

- **Never touch any Firebase project outside this table, above all project number 681255809395.** It belongs to another product. Its id is left out on purpose: `backend/test/project_config.test.js` fails if a tracked file names it.
- Claude does **not** deploy, to dev or to prod, and does not change Firebase, Google Cloud, Play Console or DNS settings. Deploys and releases are handled outside Claude's work.

## Hard rules
1. **No ticket, no work.** Every task has a numbered `TAQ` issue in the Linear team **Tashil Aqar** first.
2. **Never commit secrets**: passwords, tokens, API keys, service-account JSON, `.env` secrets, `google-services.json`, demo-account passwords, App Check debug tokens. The repo is public.
3. **Never delete demo or test accounts.**
4. **Branches:** `dev` is the integration branch, `master` is production. **Never push directly to `dev` or `master`.** Every change reaches `dev` through a pull request.
5. **Never merge** a PR and never approve your own PR. A merge happens only after `REVIEW: APPROVED` for the current head commit.
6. **Never force-push**, rewrite history, or delete branches you did not create. If the checkout has changes you did not make, use a separate git worktree (for example `../TashilRealEstate-claude-taq-NN`). `mac-local-work` is Mohamed's local branch: do not modify or delete it.
7. Do **not** write `Fixes`, `Closes` or `Resolves` in commits or PRs: a merge to `dev` must leave the ticket **On Dev**, not Done. Put the Linear issue URL in the PR body instead.
8. Do not weaken, skip or delete tests to get green. Add a test for every bug you fix.
9. Production data writes, role changes, deploys to prod and store releases need Mohamed's own approval. Never do them.

## Naming
- Branch: `claude/taq-NN-short-slug` (older branches use `cursor/taq-NN-...`; both are fine).
- Commits: `TAQ-NN: short summary`.
- PR title: `[TAQ-NN] short summary`. PR base: `dev`. PR body: the Linear issue URL, what changed, how it was tested, screenshots for UI changes.

## Checks before every handoff
```bash
# frontend, from the repo root
cd frontend && flutter pub get && flutter analyze && flutter test
# prod web build: must not contain the dev Firebase project
tool/build_web.sh --release && ! grep -q tashil-aqar-dev build/web/main.dart.js

# backend, from the repo root (Node 22, emulators, demo project, no credentials)
cd backend && node --version && npm ci && npm audit --audit-level=high && npm test && npm run check:client-keys
# after the web build above: no AI keys in the built app
npm run check:client-keys:build
```
- **Node 22** is required in `backend/`: it is the version CI and the Cloud Functions runtime use (`engines` in `backend/package.json`). `node --version` must print `v22.x`.
- These are the checks the CI jobs run. If one cannot run locally (for example, another project holds the emulator ports), say so in the handoff and rely on CI for it.

CI on the PR must be green. Put the results in the handoff comment.

## Linear: team Tashil Aqar (TAQ)

### Statuses (workflow states)
`Triage`, `Backlog`, `Proposal`, `Todo`, `Approved`, `In Progress`, `In Review (PR)`, `On Dev`, `Testing`, `Fix Needed`, `Ready for Prod`, `Done (on prod)`, `Canceled`, `Duplicate`.

There is no separate "Needs Review" status. The review verdict is carried by the **Review** label group (single choice). The status says where the ticket is in delivery; the Review label says whose turn it is.

### Labels
- **Type** (exactly one, required): New Feature, Enhancement, Bug Report, Test Finding, UI/UX, Content/Copy, Security, Performance, Tech Debt, Research, Legal/Compliance, Release/Deploy, Script.
- **Stage** (exactly one, must match the status): Idea, Proposed, Approved, Building, PR Open, On Dev, Testing, Test Failed, Fixed, On Prod.
- **Review** (exactly one while a ticket is in the review loop): `Review › Needs Review`, `Review › Changes Requested`, `Review › Review: Approved`.
- **Agent**: `Agent › Claude` (coder), `Agent › Tashil Aqar` (reviewer).
- **Area**, **Source**, **Severity** (Severity is required on Bug Report and Test Finding).

### Lifecycle
| Step | Who | Status | Stage label | Review label |
|---|---|---|---|---|
| Start work, branch from latest `origin/dev` | Claude | In Progress | Building | — |
| PR opened against `dev` | Claude | In Review (PR) | PR Open | — |
| Work ready: post `READY FOR REVIEW` | Claude | In Review (PR) | PR Open | **Needs Review** |
| Reviewer approves | Tashil Aqar | In Review (PR) | PR Open | **Review: Approved** |
| Reviewer wants changes | Tashil Aqar | **In Progress** | Building | **Changes Requested** |
| Fixes pushed: post `READY FOR REVIEW` again | Claude | In Review (PR) | PR Open | **Needs Review** |
| PR merged to `dev` (automatic) | GitHub automation | On Dev | On Dev | (removed) |
| User Test tests the exact dev SHA | User Test / Tashil Aqar | Testing | Testing | — |
| Test found problems (each one a `Test Finding` sub-issue) | Tashil Aqar | Fix Needed | Test Failed | — |
| Passed testing | Tashil Aqar | Ready for Prod | Fixed | — |
| PR merged to `master` / released to prod (automatic) | GitHub automation | Done (on prod) | On Prod | — |

A `Review › Review: Approved` verdict covers **only the head commit it names**. Any push after it voids the approval.

## Comment protocol

### Claude hands off
Post a comment that ends with `READY FOR REVIEW` on its own line, then set status `In Review (PR)` and label `Review › Needs Review`:
```
## تسليم للمراجعة — TAQ-NN
- Branch: claude/taq-NN-short-slug
- PR: <url> (base: dev)
- Head SHA: <full sha>
- Summary: …
- Checks: flutter analyze … / flutter test … / backend npm test … / CI …
- Screenshots (UI changes): …
- Open questions / needs approval: …

READY FOR REVIEW
```

### Plan review (proposals)
For a proposal, or a large or risky change, the plan is reviewed before the code:

| Keyword | Who writes it | When |
|---|---|---|
| `PLAN v1 for TAQ-NN` | Claude | First plan, posted as a comment that starts with this line. Claude waits for the answer. |
| `PLAN: APPROVED` | Tashil Aqar | The named plan version is accepted; Claude starts the code. |
| `PLAN: CHANGES` | Tashil Aqar | Numbered notes on the named plan version. |
| `PLAN v2 for TAQ-NN`, `v3`, … | Claude | The full new plan after `PLAN: CHANGES`, with an answer to every numbered note. |

A plan approval is not a code approval: the PR still needs its own `REVIEW: APPROVED`. Small fixes need no plan.

### Reviewer answers
The reviewer's comment starts with `REVIEW: APPROVED` or `REVIEW: CHANGES` on its first line and names the reviewed head SHA. `REVIEW: CHANGES` lists numbered findings, each with `file:line`, the problem and the exact fix.

- `REVIEW: APPROVED` → label `Review › Review: Approved`, status stays `In Review (PR)`. Do not push more commits; a new push voids the approval. Do not merge.
- `REVIEW: CHANGES` → label `Review › Changes Requested`, status `In Progress`.

### Claude picks up changes
When the ticket is `In Progress` with `Review › Changes Requested`:
1. Read the latest `REVIEW: CHANGES` comment and list every numbered item.
2. Fix every item on the **same branch and PR**. Add a test for every bug the review found.
3. Rerun the checks and push (never force-push).
4. Reply on the ticket with the new head SHA, and for each numbered item what changed (commit) or why not. End the reply with `READY FOR REVIEW`.
5. Set status `In Review (PR)`, Stage `PR Open`, and label `Review › Needs Review`.

### Instructions from the reviewer
A comment starting with `TASK FOR CLAUDE:` is an instruction from the reviewer to start or continue a ticket. Follow it.

Claude never writes a comment that starts with `REVIEW:`, `PLAN: APPROVED` or `PLAN: CHANGES`, and never sets `Review › Review: Approved` or `Review › Changes Requested` itself.
