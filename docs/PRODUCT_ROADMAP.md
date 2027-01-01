# Roadmap

One document for where the project is going and what keeps it healthy. Part 1 is the product roadmap (the feature list is a proposal drafted from the project's identity; the owner set the first priority). Part 2 is the maintenance backlog and decisions. Part 3 is the history of what shipped. Check items off and add a `CHANGELOG.md` entry as they land. Last reviewed 2026-12-29 (game version 4.0).

# Priorities (reviewed 2026-12-29)

Shipped: OAuth-only sign-in (Google, Discord, GitHub; no email or password), game data through 3.8, the accessibility and semantic HTML pass (axe in the system tests, skip link, dialog focus, live regions, AA contrast, phone tap targets), the whole-account optimizer, the Waveplate timeline, quick inventory entry with import and export, plan priority, shareable plan links, onboarding, hardening, the uptime workflow and the link preview image. Part 1 and Part 2 below keep the detail.

## 0. Owner actions (no code)

- [x] Create the free uptime monitor on `/up` (5 minute interval, email alerts) so the free Render instance stays awake (done: UptimeRobot). The GitHub Actions workflow is only a coarse backup; GitHub delays scheduled runs too much to keep the instance awake.
- [ ] Add the Discord and GitHub OAuth apps and their `*_CLIENT_ID` / `*_CLIENT_SECRET` variables in Render when you want those buttons (see [DEPLOYMENT.md](DEPLOYMENT.md#oauth-sign-in-setup-owner-steps)).
- [x] OAuth-only sign-in is deployed (Google, Discord and GitHub apps created, variables set in Render, `POSTMARK_API_TOKEN` deleted).
- [ ] Delete the remaining email/password accounts in Neon (they can no longer sign in; the owner decided not to migrate them). Sign in once with a provider afterwards to create a fresh account.
- [ ] Check Neon's backup window and the Neon and Render usage pages.
- [ ] A screen reader pass (NVDA, VoiceOver or TalkBack) and a real phone pass; automation cannot cover either.
- [ ] Edit the PR descriptions that carry the appended footer.

## 1. Next

Goal agreed with the owner on 2026-12-30: a complete product that can stay public, as a portfolio piece and for anyone who wants to use it. It is finished when a new visitor can plan, enter materials, see what to farm, log it and level up, all without an account. After that: game data updates and fixes only. On 2026-12-31 the owner added the measure for the end result: simple, lovable and complete. Prefer removing or merging over adding.

1. **"I leveled this up"** (item 16, shipped in 2.3.0).
2. **Guest access** (item 28, shipped in 2.4.0).
3. **"Log a run"** (item 7, shipped in 2.5.0). 2.5.1 followed with a security and hardening pass.
4. **"Ways to finish sooner"** (item 29a), the **complete API** (items 26 and 27), the **older code cleanup** (item 32) and "Sign out everywhere" (shipped in 2.6.0).
5. **"Ask about your plan"** (item 29b, v2.7.0), which replaces the current AI summary. Built; waits for the choice of AI provider (see the open question below).
6. **Drop the unused password columns** (`reset_password_*`, `remember_created_at`) in a release after 2.6.0, so a rollback never needs them.
7. **Redesign and CSS cleanup** (item 31, v2.8.0). After the features, so each screen is redesigned once.
8. **Public polish** (item 30, v2.9.0), with the README rewrite last so its screenshots stay current.

A security review runs alongside: fixes ship as soon as they are ready, and one last pass covers everything before the app is called finished.

Until step 7, new screens reuse existing styles. Every release also updates the README facts it changes.

Not needed for the finished product, open for later: the this-week view (9), Echo plans (11), a Discord bot (12), localization (13), player drop data (24) and the other ideas in Part 1.

Costs: the AI features, API keys and syncing need sign-in, so guests never cause a paid call. Hosting stays on the free plans until real traffic needs more.

**Open question before "Ask about your plan" ships:** the owner chose to stay on Gemini for now (free tier, 2026-12-30). [Google's terms](https://aistudio.google.com/docs/terms) allow only the paid tier for apps offered to users in the EEA, Switzerland and the UK, and do not allow apps likely to be used by people under 18; on the free tier prompts may be used to improve Google's products. `gemini-3.1-flash-lite` is deprecated, with May 7, 2027 as its earliest shutdown date. Decide then: paid tier, an 18+ confirmation, or another provider.

## 2. Maintenance and later

- Optional terms page; an error tracker.
- Part 1 "Next" and "Later" items stay as listed.

# Part 1: Product

## Identity

Pangu Terminal "tracks material needs against your inventory, shows what you can craft instead of farm, and prioritizes what's left to farm" for *Wuthering Waves* players.

**Mission:** never spend a Waveplate (or an evening) farming something you already own, can craft, or do not need yet.

The product has one loop, and every feature should strengthen it:

1. **Plan** what you want to build (costs).
2. **Know** what you own (inventory) and what synthesis already covers.
3. **Decide** where the next Waveplate goes (farming priority, advisor).
4. **Update** as the game gives you drops, then repeat.

## Principles

- **Numbers first, advice second.** The LLM advisor only explains numbers the app computed; it never invents data.
- **Zero friction to try.** Guests can plan, track inventory and use the optimizer without an account; signing in adds the advisor, the API and other devices. Accounts must not force players to hand over personal data.
- **Game data is data.** Patch content should be a seed change, not code (see [GAME_DATA.md](GAME_DATA.md)).
- **Honest about uncertainty.** Drop rates are averages from a community spreadsheet; say so wherever they are used.
- **Small and fast.** One Rails app, no heavy infrastructure, cheap to run on a free tier.

## Non-goals

- Reading or automating a player's game account, memory or screen (no credentials, no scraping of player data).
- Paid tiers, ads or selling data.

Not planned now, but open to revisit (owner, 2026-12-29):

- **Damage calculator:** needs every multiplier, buff and rotation kept right each patch, and does not help decide what to farm.
- **Full Echo or build optimizer:** needs the same damage math. Echo leveling costs are a farming question and are item 11.
- **Pull tracker:** importing pull history means handling access to a player's records, which conflicts with the first non-goal. A manual "how many pulls by this banner" estimate would not (item 22).

## Feature roadmap

Size: S under a day, M a few days, L a week or more. "Data" means it needs game data from the owner first. Order within each group is the recommended order.

### Now

| # | Feature | Why it fits | Size | Needs |
| --- | --- | --- | --- | --- |
| 1 | **OAuth sign-in (Google, Discord, GitHub)** (owner priority; a tester did not want to share an email). **Shipped**; owner still has to create the OAuth clients and set the env vars, see [DEPLOYMENT.md](DEPLOYMENT.md#oauth-sign-in-setup-owner-steps). | "Zero friction to try": players should not have to hand over an email. | L | done |
| 2 | **Whole-account optimizer** (shipped): run the optimizer over all plans (or a chosen set) instead of one at a time | The core question is "what should I farm next across everything I want". `Plan.fetch_materials_summary` and `SynthesisService` already aggregate. | M | none |
| 3 | **Waveplate timeline** (shipped, values confirmed 2026-10-24): turn total Waveplates into "about N days of regeneration" (builds on 2) | Makes the plan feel real and helps players choose what to build first. | S | confirm the regen rate and cap (assumed 1 Waveplate per 6 minutes, cap 240) |
| 4 | **Faster inventory entry** (shipped: quick entry page, JSON/CSV import and export): grid with keyboard navigation, JSON/CSV export and import (the API already exposes inventory) | Inventory is the highest-effort part of using the app; less friction means more accurate advice. | M | none |
| 5 | **Plan priority** (shipped): order plans and weight the optimizer toward the top ones | Lets "farm for X first" be explicit instead of implied. | M | pairs with 2 |
| 6 | **Shareable read-only plan link** (shipped): a tokenized public page of a plan and its totals (shows no username or email unless the owner opts in) | Community growth and "help me plan" threads; works for guests. | M | a nullable `share_token` on `plans` |

### Next

| # | Feature | Why it fits | Size | Needs |
| --- | --- | --- | --- | --- |
| 7 | **"Log a run"** (shipped, `RunLog`): after farming a source, see the average drops, correct them and add them to inventory | Closes step 4 of the loop without retyping counts. | M | none |
| 8 | **Event multipliers**: manual toggle such as "2x forgery drops this week" that scales source drop rates | Events change the right answer; a manual toggle is cheap and honest. | S | none |
| 9 | **This-week view**: weekly boss and challenge runs left, reset timers, what to run today. The time estimate already includes the weekly claim limit (it assumes none of this week's claims are used) | The advisor already prioritizes weekly content; make it a checklist. | M | reset times from the owner |
| 10 | **Patch-day tooling** (shipped as the `game-update` skill, `game_data:check` and `game_data:download_images`; a single data file per patch is still open, see Part 2) | Keeps content updates minutes long, which protects the "stays current" promise. | M | none |
| 11 | **Echo leveling plans, with Tacet Fields and Echo EXP** as farming sources | Finishes Waveplate coverage. Tacet Fields are only useful once people can plan Echo levels. | M | Echo leveling costs. Drop data is in: Echo EXP per run for SOL3 phases 1 to 8 is 11545, 11529, 16063, 20609, 21951, 23061, 23677, 24155 at 60 Waveplates (community spreadsheet, 2026-12-29) |
| 26 | **API catches up** (shipped in 2.6.0)**.** (a) `GET /optimizer`: the site's result for all plans or chosen ones (places to farm with runs, totals, time needed, materials not counted yet), because `waveplate-summary` still estimates each material alone. (b) `GET /profile` and `GET /plans/:id`. (c) `GET /subjects`: the Resonator and weapon names `POST /plans` accepts. (d) Fix input handling: an unknown `subject_type` gives a 500 instead of a 422, and `sol3_phase` accepts "3abc" as 3. Only additions, so v1 clients keep working | The API gives a worse answer than the site. Item 12 (Discord bot) needs (a). | S | none |
| 27 | **API writes** (shipped in 2.6.0): `PATCH /inventory` for a partial update, `PATCH` and `DELETE /plans/:id`. Reuses the inventory changes from item 16. Each key is "Read only" (default) or "Read and write", chosen when it is created; a read-only key that tries to change something gets a 403. No finer scopes or expiry for now | Lets a script or bot keep an account up to date. | M | one new column on `api_keys` (migration; show it to the owner before running) |
| 16 | **"I leveled this up"** (shipped, `PlanLevelUp`): pick the levels reached; the app subtracts the materials from inventory and moves the plan's current levels forward | Closes step 4 of the loop; today both are edited by hand. | M | none |
| 28 | **Guest access** (shipped): inventory, dashboard and optimizer without an account; signing in keeps what was entered | Today guests can only plan, so they never see the runs-and-days result. | M | guest inventory storage (migration; show it to the owner first) |
| 29 | **A useful advisor**. (a) "Ways to finish sooner" (shipped in 2.6.0): the app recalculates plans with small changes (a skill at 8 instead of 10, one plan first) and shows the runs and days saved; no AI, open to guests. (b) "Ask about your plan": typed or suggested questions; the AI picks the calculation, the app does the maths, the AI explains it. No team or damage advice. Start at 10 questions a day per user, and count every model call in the overall cap | The summary only rewords numbers already on the page. | L | 20 test questions to choose the model; the open question in section 1; privacy page update |
| 30 | **Public polish**: home page with a real example result; README rewritten for a portfolio reader (the problem, a screenshot and the live link first, then the engineering decisions and what was learned; setup detail and the file listing move to `docs/`; fresh screenshots); terms page, error alerts, basic usage counts, license check | Safe to leave running, clear to a portfolio visitor. | M | error alerts may need a gem or outside service (ask first) |
| 31 | **Redesign and CSS cleanup**: one scale for text, spacing, corners and shadows in `tokens.css`, shared button, card and dialog styles, one set of breakpoints, then a UX pass over home, dashboard, planner, inventory and optimizer | Only colors are shared today. On 2026-12-30 the 43 stylesheets used 49 font sizes, 23 corner radii, 17 shadows, at least 10 button styles and 5 phone or tablet widths, and some classes were defined in several files. | L | owner's choice of look (keep the dark terminal style or change it) |
| 32 | **Older code cleanup** (shipped in 2.6.0): the two ascension planners (about 420 lines, much of it alike), `PlansController`, `InventoryItemsController`, `SynthesisService` and `PlanForm`; one way to estimate runs instead of `DropRateService` beside `FarmingRoute`; remove what nothing uses, such as unused dashboard numbers and the password parts of sign-in | Simple to read and change; it is the code a portfolio visitor opens first. | M | tests that pin today's results first; removing sign-in columns needs a migration (ask first) |
| 23 | **More accurate optimizer** (shipped, `FarmingRoute`): count crafting of the lower tiers farmed in the same runs, and the Shell Credit and EXP that boss, weekly and forgery runs also give, then add simulation runs only for what is left. Cards still target one material and show what else the runs give | A full Resonator at SOL3 phase 7 is estimated to drop from 17,240 to about 5,300 Waveplates. | M | side drops from the community spreadsheet (owner has it) |
| 24 | **Player drop data**: share the drops from "Log a run" (item 7) anonymously to improve the rates. Ask for every run in a session, hold outliers for approval, weight by run count together with the spreadsheet, show the sample size | Rates improve with use. | L | new table and a privacy policy update, both shown to the owner first |
| 25 | **Unopened choice chests**: enter how many material choice chests you hold and let the optimizer spend them on the costliest materials | Players cover rare tiers this way, so totals read high without it. | M | chest types and contents |
| 17 | **Plan a Resonator and weapon together** in one flow | Most players build both at once. | S | none |
| 18 | **"Can I build this now?" badge**: plans the inventory already covers, and how close the others are | Shows progress without opening the optimizer. | S | none |

### Later (validate demand first)

| # | Feature | Notes | Size |
| --- | --- | --- | --- |
| 12 | **Discord bot or other API clients** using `/api/v1` tokens ("what should I farm today?") | The API and rate limiting exist; a thin client would test whether players want it outside the web app. | M |
| 13 | **Localization** (for example zh, ja, ko): UI strings and game terms | Large player base; needs a translation source for material names. | L |
| 14 | **PWA and offline** | Useful on mobile while playing. | M |
| 15 | **Account backup/restore** (JSON) | Reassures users; overlaps with 4. | S |
| 19 | **Banner planning**: current banners with end dates and a "plan this" button | `GameData::OfficialNews` already reads banner news. | M |
| 20 | **Phone use**: one-handed layout next to the game | Pairs with 14. | M |
| 21 | **Scheduled `game_data:check`** that alerts the owner when a patch differs | The check exists; it only needs a schedule and an alert. | S |
| 22 | **Pull savings estimate** from a typed-in Astrite count | Not about Waveplates, so lowest priority. | S |

**How to pick:** a feature belongs if it reduces wasted Waveplate or shortens the time to "I know what to farm". Prefer items that need no new game data. Each shipped item adds a `CHANGELOG.md` entry, tests, and an update to this file.

**Why this order:** 1 (done) was the owner's priority and unblocks wider testing. 2 and 3 are the biggest mission gains from code that already exists. 4 improves the accuracy of everything after it. 5 and 6 build on 2. Items 7 to 11 extend the loop once the core is strong; start 11 when the Tacet Fields data is available.

### Before sharing publicly (done 2026-10-23)

Contextual onboarding (dashboard checklist and empty-state hints) and a hardening pass shipped before the feature items: daily advisor budget and creation throttles, an enforcing Content-Security-Policy with a Permissions-Policy, link previews, `robots.txt` and a sitemap (see [CHANGELOG.md](../CHANGELOG.md), [ARCHITECTURE.md](ARCHITECTURE.md)). Still open and not code: keep the free Render instance awake (it sleeps when idle, so the first visitor waits up to a minute; a free uptime monitor pinging `/up` every 10 minutes fits within the monthly free hours), confirm Neon's backup window, and consider a 1200x630 preview image.

### Item 1: OAuth sign-in (replaces the username spec)

The earlier plan (username accounts, optional email, recovery codes, `/recover`) is **superseded**. The owner chose OAuth-only account creation: players sign in with Google, Discord or GitHub, no email or password is entered, and the app requests no email scope (Discord `identify`, Google `openid profile`, GitHub none). Reasons: it removes the email objection directly, avoids building recovery codes and a recovery throttle, and offloads credential storage and account recovery to the providers. Email/password sign-in, sign-up and reset were removed once only a couple of legacy accounts remained. Design and decisions are in [ARCHITECTURE.md](ARCHITECTURE.md#authentication-and-ownership); `users.email` is nullable and `identities` holds `(provider, uid)`.

# Part 2: Maintenance backlog

## Game data (waiting on the owner)

- [x] Suoming, Lily and their weapons Unspoken Rue and Lullaby are in the seeds (3.7 and 3.8 debuts), with the owner's wiki-sourced materials, the new flowers Miasmic Branch and Reverie Lily, art and skill icons. Adding a Lahai-Roi-era Resonator or weapon is a seed-list edit (`LAHAI_ROI_*`, see [GAME_DATA.md](GAME_DATA.md)); never add one without the owner's data.
- [ ] Check cost tables (`04_cost_templates.rb`) and the SOL3 phase range (`DropRate::SOL3_PHASES`) against the current version (4.0). Resonator and weapon ascension, skill and Forte node totals match the game data (`bin/rails game_data:check`, 2026-12-28); EXP costs, the phase range and the drop rates of the 4.0 sources are still unchecked.
- [ ] Echo leveling costs (see feature 11; the Tacet Fields drop data is in).

## Game data integrity

- [x] Planners raise in development and tests, and log in production, when a cost has no matching material (`MissingMaterialReporting`).
- [x] At low SOL3 phases the optimizer totals leave out materials that do not drop yet, so a plan can read "0 / Ready now". Say how many materials are not counted next to the totals.
- [x] Run estimates ignored synthesis of what is farmed. The rarest forgery tier decides the runs (67 five-star at 0.202 a run = 332 runs), although lower tiers from the same runs craft into it 3:1. Counting that, a full Resonator's forgery set is about 48 runs at SOL3 phase 7 (2,413 two-star equivalents at about 51 a run, the spreadsheet's "Converted to 2*" column). Found 2026-12-29.
- [ ] `SynthesisService` raises on a material id that no longer exists, and ignores owned EXP items when a need is above rarity 2. The planner produces neither today. Found 2026-12-29.
- [ ] Unique indexes on the material map tables and `weapon_type_materials` (migration; show it to the owner before running).
- [ ] Before the next big patch: game data in YAML, direct forgery links instead of `region`, and stored game ids.

## Inventory saves

- [x] A Quick entry page opened before a level-up saves its old numbers over the new ones, because it posts every field. Save only the fields that were edited. Worth doing before "Log a run", which changes the inventory in the same way.
- [x] Level up locks inventory rows by id, while quick entry and import write in form or file order, so two saves at the same instant could make one fail (nothing is lost). Use one order everywhere.
- [x] Confirming a level-up for a plan that was already removed in another tab gives a 404 inside the dialog instead of a message.
- [ ] The single-material edit dialog saves when it loses focus, so one left open during another change can write its old number. Quick entry already guards against this; use the same check. Found 2026-12-31.

## Verification workflow follow-ups

- [ ] `test/feature_map_test.rb`: the Routes check accepts any non-empty text and a trailing `*` matches on prefix only. Require backticked paths and resolve them with `Rails.application.routes.recognize_path` (or compare `route.defaults[:controller]` with the Controller column).
- [ ] `test/proof_rules_test.rb`: the `bin/setup` check greps the script and never runs it. Run the copy logic against a temp directory.
- [ ] The ask rules now use mid-pattern wildcards (`Bash(*db:drop*)`, `Bash(*git*push*)`, `Bash(*curl* -d*)`); confirm in a real Claude Code session that the permission matcher honors them. Known gaps: `rm` variants such as `rm -Rf` or `find -delete`, `nc`/`ssh`/`scp` and other outbound tools, and shell wrappers such as `bash -c`. The matching deny rules for `db:drop`/`db:reset` spellings in `.claude/settings.json` need the owner's approval (draft kept out of the repo).

## Platform

- [x] Production database confirmed: Neon PostgreSQL **17.11** (pooled endpoint), matching CI and `docker-compose.yml`. CI's `system-test` job now pins `postgres:17` too.
- [ ] Ruby 3.4.13 and PostgreSQL 17 bumps: change together when there is a reason (security release or a gem requiring it). No reason today.
- [ ] GitHub Actions versions in `ci.yml` are managed by Dependabot.

## Documentation

- [x] `TODO(owner)` items in [DEPLOYMENT.md](DEPLOYMENT.md) answered by the owner on 2026-10-23: five Render env vars, pooled Neon endpoint, `WEB_CONCURRENCY=2`, no Render shell (maintenance tasks run from a local checkout against Neon; see "Running tasks without a Render shell").
- [ ] Keep `docs/API.md` examples in sync with `app/serializers/` when response shapes change (the forte-node booleans in the serializer output are intentional; plans store `0/1` integers).

## Observations and decisions

- The occasional unexplained CI failure of the `test` job was a flaky rate limit test (a request burst straddling a one-minute throttle window); the tests now freeze time. If another intermittent failure shows up, find it by running the suite several times before re-running CI.

Decided to leave as is (revisit only if the stated trigger happens):

- Solid Queue is only used if `SOLID_QUEUE_IN_PUMA` is set (default is the in-process `:async` adapter, so no Render change is needed). Solid Cable is installed but unused (Rails 8 default; Turbo Stream broadcasts would use it). Kept because removing them means changing the multi-database production config for no gain. Revisit if the extra tables bother you.
- With no Render shell, rake tasks run from a local checkout against Neon. If a paid instance is ever used, the shell makes these simpler.

# Part 3: History

## v1.1.0

- Documentation foundation (`docs/`, `AGENTS.md`, `CLAUDE.md`).
- Drop rates re-verified against the community spreadsheet screenshot for 3.7 (no changes needed).
- Kamal deployment removed (kept only in git history; see [DEPLOYMENT.md](DEPLOYMENT.md#history)).
- Dependencies bumped, including `ruby_llm` 2.0.0 (1.16.0 had a high-severity ReDoS advisory) and the Gemini model moved off the deprecated preview id.

## v1.2.x

- Game data 3.2 to 3.7 phase 1: 12 Resonators, 11 weapons, new materials, sources and mappings; seed data integrity tests.
- Image tooling (`images:missing`, `images:download`, Fandom URL derivation) and image assets for the new content.
- `image_processing` removed (unused).

## v1.3.0

- Guest plan uniqueness scoped by `guest_token`; API 500s log class and backtrace; `LlmClient` fallback is one constant.
- `OptimizerService` extracted; farming advice cached one day per prompt digest.
- Tailwind removed; stylesheets split into `base/` plus per-component files; fonts loaded via `<link>`.
- `libvips` removed; agent guidance rewritten with workflow, boundaries and a definition of done.

## v1.4.0 and v1.4.1

- Stale plans: `PlanRecomputer` / `bin/rails plans:recompute` (dry run by default) rebuilds stored totals after a calculation bug fix.
- Production verified; optimizer no longer 500s without a SOL3 phase; one `DropRate::SOL3_PHASES` range and a `User#sol3_phase` validation.
- `SKILL_LABEL_OVERRIDES` single source; inventory edit HTML failure redirects; `APP_HOST` / `EXTRA_HOSTS`; `bin/dev` runs the server directly.
- `bin/rails plans:prune_guests` (manual, dry run by default); `LlmClient` logs every failure class; `bin/rails advisor:check`.

## v1.5.0

- `PlanForm` driven by one `SKILLS` list; plan errors over plain HTML redirect instead of 406.
- `db:seed:if_changed` (`SeedGuard`) skips the seed when unchanged; `FORCE_SEED=1` forces.
- Region/forgery-set membership is data (`resonators.region`, `weapons.region`), validated by `ForgeryRegion`.
- Farming Advisor off the request thread (`FarmingAdviceRequest`, `FarmingAdviceJob`, `advisor-poll` controller); `:async` adapter unless `SOLID_QUEUE_IN_PUMA`.
- `thruster` 0.1.27 and `ruby_llm` 2.1.1; CI `system-test` pinned to Postgres 17 and the Cuprite options fixed; this roadmap.
