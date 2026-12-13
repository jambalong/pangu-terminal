---
name: verify
description: Produce proof that a change in this repo works before calling it done. Use after any code, view, route, seed or API change, or when asked to verify, prove or check the work.
---

# Verify

Goal: end with an evidence block John can read in 30 seconds. Never write "should work". If a step was not run, say so and why.

## 1. Scope the change

- `git status --short` and `git diff --stat` against `main`.
- Open `docs/FEATURE_MAP.md`; find the rows for the touched controllers, services or views. Those rows name the tests that prove each feature.

## 2. Run the checks (cheapest first, stop and fix at the first failure)

1. Targeted tests from the feature map: `bin/rails test <files>`.
2. `bin/rubocop`.
3. `bin/brakeman --no-pager` if controllers, params or queries changed.
4. Full suite: `bin/rails test`. Compare coverage with the baseline in the last verify report (SimpleCov prints it).
5. Seeds or game data changed: CI and `bin/ci` run `env RAILS_ENV=test SEED_STRICT=1 bin/rails db:seed:replant` (`SEED_STRICT=1` is what makes a broken seed exit non-zero; without it the seeds swallow errors). `.claude/settings.json` denies that command to agents, so do not run it yourself: report it as **not run**, say CI covers it, and ask John to run it (or `bin/ci`) before the push.
6. UI flow changed: `bin/rails test:system`. If Chrome will not launch on this machine (for example, on John's WSL2 box `libnspr4.so` is missing; a local condition, not a project limit), report system tests as **not run**, say why, and point to CI, which runs them. `BROWSER_PATH` can point at another Chrome.

Needs Postgres: `docker-compose up -d` (container `pangu-terminal-db-1` on :5432). Never run `db:seed`, `db:reset` or `db:drop` against anything but the local test database.

## 3. Use it like a user

- UI: start `bin/dev`, drive the page in a browser (the `run` skill), and take a screenshot of the changed screen. Look at the screenshot; do not just save it.
- API: call the endpoint with a real API key against the dev server and show the status code and JSON. Also call it as a different user and show the 404.
- Calculation or seed changes: trace one number to its source (the seed row or spreadsheet value) and show both.

## 4. Bug fixes

Show the new test failing before the fix (stash the fix, run, restore) and passing after. Paste both results.

## 5. Report format

```
VERIFIED
- Change: <one line>
- Ran: <command> -> <result with counts, e.g. 643 runs, 0 failures>
- Coverage: <line %, branch %> (baseline <..>)
- User-level check: <what was driven, screenshot path or curl output>
- Environment: Ruby <x>, Postgres <x>
NOT RUN
- <step> -- <reason>
NEXT
- Fresh session: /code-review, then John's look before any push or PR.
```

Do not push, open a PR, merge or deploy from this skill. Those are one-way doors and need John's yes.
