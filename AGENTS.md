# AGENTS.md

Rules for every agent (and human) working in this repository. Short and hard on purpose; details live in `docs/SPEC.md` and `docs/design/pipeline.md`, the maintainer's local notes, which are not in the repository.

## Focus
- Work only on the current focus: the "第一个功能" section of `docs/SPEC.md` (or "当前焦点" in `docs/plans/路线图.md` once it exists). Do not start later items early.

## Structure
- One entry, stages, ledger and fetch. `scripts/crypto_research_ctl.sh` only parses arguments, takes the lock and hands over. Each stage owns one directory under `scripts/` holding its shell entry and its perl calculations. What stages share lives in `scripts/ledger/` (the only writer of the ledger) and `scripts/fetch/` (fetching and source fallback). No empty directories, no `utils` / `common` / `helpers` drawers.
- Dependencies point one way: entry -> stages -> ledger and fetch. The ledger and the fetch layer know no stage; stages exchange data only through the ledger tables.
- Numbers enter the ledger through scripts only. A model's judgments go into `judgments.tsv` through a command, each row citing fact or claim ids that exist. Never type a number into a report.
- A missing value is `n.d.` with a reason (`源不可用` or `检索范围内未发现`), never 0 and never a neutral default.
- Read configuration in one place only (the entry): the research home, the fetch command. Reject bad input; never silently fix, truncate or drop it.

## Code
- Identifiers and comments in English. The ledger vocabulary, what the commands print and the report are Chinese, because the reader reads Chinese.
- Runs on bash 3.2 with BSD tools; perl core modules only (JSON::PP, Digest::SHA). No jq, python or `flock` command at run time, no GNU-only options.
- A comment states a constraint the code cannot show, never what the next line does.
- To break a rule in this file or in `docs/SPEC.md`, change the rule first, in the same change, with the reason.
- Claims that something is "not worth it" or "mainstream" need a source with an evidence grade (A–D, X); otherwise mark them `[待证据]` and do not use them to drop a requirement.

## Verify before done
- Run `make verify` and see it pass. Do not weaken, skip or delete tests to make it pass.
- The Full Verify stays one line; new steps go into its entry (the Makefile targets), not a second command.
- Tests never reach the network or the real research home: they replace the fetch command with a stub and point the home at a temp directory. Live checks are the separate smoke command; its result and date go into `SMOKE.md`.
- Everything that ships reads tracked files only: `docs/` is not in the repository, so no test, lint step or script may depend on it.
- A stage's acceptance is a failing case before the stage is implemented. Expected values in a fixture are computed independently of the code under test, and the fixture says how.

## Git
- Commit only your own changes, by explicit path. If a file also holds someone else's uncommitted edits, stage your hunks only (`git add -p`).
- Never run `git add -A` (the one exception: a new repository's first commit right after its pre-commit check passes), `git commit -a`, `git stash`, `git restore`, `git checkout -- <path>`, `git reset --hard`; never reformat or revert changes you did not make; never commit lockfile changes you did not cause.
- Never commit secrets (`.env*` except examples, keys, tokens), files over 5 MB or build output; ignore them in `.gitignore`.
- Never push, create remotes or deploy without an explicit instruction.
- Agent plans and drafts stay in git-ignored `.local/` directories, never in tracked docs. Research runs under `workspace/` are never committed.

## Where to find
| What | Where |
|---|---|
| Spec, stack choice, current focus, assumptions | `docs/SPEC.md` |
| Pipeline, ledger tables, data items, report skeleton, borrowed rules and where each came from | `docs/design/pipeline.md` |
| Data sources and when each was last verified | `docs/design/data-sources.md` (local); the dated live runs are in `SMOKE.md` |
| Reading notes the design rests on (transcripts; the originals win) | `docs/survey/` |
| Full Verify | `docs/SPEC.md` "## Full Verify" |
