@AGENTS.md

## Claude Code notes

- Follow the **Workflow**, **Definition of done** and **Boundaries** sections in `AGENTS.md`. They are the contract for every change.
- Before finishing a change: `bin/rubocop` and `bin/rails test` (system tests via `bin/rails test:system` when UI flows change). They need Postgres (`docker-compose up -d`, or the sandbox recipe in `AGENTS.md`) and a `.env`.
- Keep docs in sync: if you change routes, API responses, schema, seeds workflow or deployment, update the matching file in `docs/` and add a `CHANGELOG.md` entry.
- Never run `db:seed`, `db:reset` or `db:drop` against a production `DATABASE_URL`.
- Don't edit `config/credentials.yml.enc` or print secrets; ask the user for credentials-related changes.
- Open a PR only when asked; develop on the branch you were assigned.
- Commit messages and PR descriptions contain only the change itself: conventional prefix, a short summary, and a body when useful. No trailers or tool/AI attribution lines unless the user asks for them.
- `.claude/settings.json` pre-approves the safe dev commands (tests, rubocop, brakeman) and blocks reading secrets and destructive database tasks. Do not widen it without asking.
- Large or ambiguous work: write a short plan first (scope, files, tests, budget), then execute phase by phase with one commit per phase, each passing rubocop and the full test suite.

## Proof rules

These sit on top of **Definition of done** in `AGENTS.md`. They apply to every change.

1. **Done means proven.** A claim of "done" or "fixed" comes with evidence: the command and its real output, a screenshot, or a number traced to the file or query it came from. "Should work" is not evidence. If something was not run, say so and why. Name the Ruby and Postgres versions the checks ran on.
2. **Test it the way a real user would.** UI changes get a system test (Cuprite) or a real browser pass with a screenshot. API changes get a request test that asserts the JSON contract and the 404 for a non-owner. Prefer the user-level test over a unit test of an internal.
3. **A separate reviewer grades the work.** After finishing, run `/code-review` in a fresh session (not the one that wrote the change). Findings are fixed or answered before the work counts as finished. The author does not grade their own work.
4. **One-way doors always get John's own look first.** Push, open or merge a PR, deploy, publish a release, delete data or branches, send anything to an outside service, spend money, and any migration or seed against shared data. Stop, show the exact command and what it will change, and wait for a yes. Your personal, untracked `.claude/settings.local.json` makes these ask; the required rules are documented in `docs/DEVELOPMENT.md#claude-code-local-settings` and a test checks that doc. Do not work around them. Approval for one door does not carry to the next.
5. **Corrections become checks.** When John corrects something, turn it into a test or a rule a check enforces (a test, a rubocop rule, a CI step) and log it under **Applied learnings**. A correction that lives only in chat will be repeated.

The `verify` skill (`.claude/skills/verify/SKILL.md`) is the repeatable way to produce the evidence for rules 1 and 2. `docs/FEATURE_MAP.md` says which test proves which feature.

## Applied learnings

One line per correction: `date: what was wrong -> the check that now enforces it (file)`. Newest first. `test/proof_rules_test.rb` fails if this heading is removed.

- 2026-12-29: asked John for Waveplate costs that follow from the source type -> every source must cost its type's amount (`test/models/seed_data_integrity_test.rb`), and the `game-update` skill lists the known patterns.
- 2026-12-29: one shared source for five weapon types halved the runs for two Resonators -> every forgery source must drop exactly one weapon type's set (`test/models/seed_data_integrity_test.rb`).
- 2026-12-12: no AI attribution or trailers in commits or PRs -> `attribution` is blank in `.claude/settings.json` and `test/proof_rules_test.rb` fails if it is not.
