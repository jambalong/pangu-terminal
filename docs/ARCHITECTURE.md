# Architecture

Pangu Terminal is a conventional Rails 8.1 monolith (Hotwire front end, PostgreSQL, Docker deploy). This document explains how the pieces fit together and why; see [DATA_MODEL.md](DATA_MODEL.md) for tables and [GAME_DATA.md](GAME_DATA.md) for domain concepts.

## Request flows

**Planning (web).** `PlansController` -> `PlanForm` (`app/forms/plan_form.rb`) -> `ResonatorAscensionPlanner` / `WeaponAscensionPlanner` -> result stored in `plans.plan_data` (`input` + `output`, where `output` maps `material_id => quantity`). Plans belong to a `User` or, for guests, to a `guest_token` cookie.

**Inventory and reconciliation.** `InventoryItemsController` edits per-user quantities (Turbo Stream response). `SynthesisService.new(owned, required).reconcile` compares `owned` against a plan's (or all plans') `output` and reports needed / satisfied / deficit / craftable.

**Optimizer.** `OptimizerService` (called from `OptimizersController#index` and `#advise`; takes `plans:`, one or several, summing their `plan_data` outputs before reconciling, so the whole account or a chosen set is optimized together). `WaveplateTimeline` turns the total Waveplate cost into regeneration time (game values `REGEN_MINUTES = 6`, `CAP = 240`, confirmed by the owner on 2026-10-24); weekly boss runs beyond 3 a week (one pool, `WEEKLY_CLAIMS`) set the time instead when that is slower; the optional `waveplate_bank` param (clamped to 0..240, remembered in the session) is subtracted first. The selection lives in the session: `optimizer_all` (every plan, dynamic) or `optimizer_plan_ids`; a single `plan_id` param is still accepted, and ids that are not the user's are ignored. Reconcile -> keep materials with a deficit -> `FarmingRoute` for the user's `sol3_phase` (boss, weekly and forgery runs first, a forgery set as the fewest runs that cover it with 3:1 crafting and spares; then the Shell Credit and EXP those runs give is subtracted; then simulation runs for the rest) -> run totals, per-material runs and `locked_count` (materials that do not drop at this phase yet); `FarmingPriorityService` then ranks source types. The advisor panel is a separate Turbo Frame request (`/app/optimizer/advise`) handled by `FarmingAdviceRequest`, which never waits on the model: advice is cached in `Rails.cache` for one day keyed by a SHA-256 digest of the prompt (`FarmingAdvisorService#cache_key`), so identical optimizer state is served instantly. On a miss it marks the key pending, enqueues `FarmingAdviceJob` (arguments `[user_id, plan_ids]`) once (counted against a daily per-user and overall budget, `ADVISOR_DAILY_LIMIT_PER_USER` / `ADVISOR_DAILY_LIMIT_GLOBAL`; when spent it answers `:limited` with a notice and enqueues nothing) and answers with a loading card; the `advisor-poll` Stimulus controller re-fetches the frame every 2s (at most 30 times). The job calls `FarmingAdvisorService#generate` -> `LlmClient` -> RubyLLM (Gemini), caches a real answer, and on `LlmClient::FALLBACK_MESSAGE` leaves a 30s failed marker so the next poll shows the fallback instead of looping (the fallback itself is never cached).

**Ways to finish sooner.** `/app/optimizer/finish-sooner` -> `FinishSooner` -> `PlanWhatIf`. It tries small target changes to the selected plans (a skill stopping at 8 or 6, the lowest level of the same rank, the last ascension rank left out, another plan moved to the top; for a Resonator the rank is offered only once no skill level or Forte node is left, because in the game the rank limits how far those can be raised and our data does not hold the limits) on unsaved copies, through the same `PlanForm`, planners, `OptimizerService` and `WaveplateTimeline` as the page, so each number equals what the page would show after the real change. No AI, and guests get it too. Only changes that save time are listed (at most 4). Only the first 12 plans are changed, totals cover every selected plan, and above 12 no plan is moved. It is its own Turbo Frame because it runs the optimizer many times (up to 120 for 12 plans, sharing one `FarmingData`); the results do not wait for it. Its HTML, which holds nothing personal, is cached for 10 minutes under a digest of the selected plans, the owned quantities, SOL3 phase, banked Waveplates and `FinishSooner::CACHE_VERSION`. The response sends no session cookie, so a slow one cannot undo a newer selection or a sign-out.

**API.** `/api/v1/*` inherits `Api::V1::BaseController` (`ActionController::API`), authenticates via bearer token, and reuses the same services. A key is read only unless `can_write` is set; `BaseController` answers 403 to its non-GET/HEAD requests, right after the 401 check, so new endpoints are protected without extra code. See [API.md](API.md).

## Authentication and ownership

- Web users: Devise (`database_authenticatable, omniauthable`; the first stays because the session stores a part of `encrypted_password`, which is empty, and without the module everyone would be signed out once). Accounts exist only through OAuth (Google, Discord, GitHub): `Users::OmniauthCallbacksController` finds an `Identity` by `(provider, uid)` or creates a `User` plus `Identity`, then signs in (the callback controller claims guest data just before it signs the person in). Providers are read from ENV by `OauthProviders` (`config/initializers/00_oauth_providers.rb`); a provider with unset variables registers no strategy and shows no button, and with none set `/sign-in` says sign-in is unavailable. Scopes request no email (GitHub requests no scope at all), so OAuth users have `email = NULL`. Provider names are never stored: a new account gets a neutral lowercase username (`User.generate_display_name`, `rover-1234`) that the user can edit in Settings (3 to 16 characters so the navbar never needs an ellipsis; CSS still caps `.user-badge` for older long names). Linking happens only while signed in (never by matching email, which would allow account takeover via an unverified provider email); `IdentitiesController#destroy` unlinks only while another provider stays linked. The request phase is POST-only (`omniauth-rails_csrf_protection`). Reasons for OAuth-only: a tester would not give an email, and a password scheme needs reset email, recovery and its own abuse handling, while the providers already handle all of that.
- **Sign out everywhere** (Settings) raises `users.session_version`. It is part of `User#authenticatable_salt`, which every session holds and every request compares, so all sessions of the account end at once, copied cookies included, without a session table. The normal sign-out only clears the cookie in that browser. API keys are not affected.
- There is no password sign-in, sign-up or reset: `config/routes.rb` routes only `GET /sign-in` (the provider buttons), `DELETE /logout` and `/settings` (edit, update, and `DELETE` to delete the account). `ApplicationController#configure_permitted_parameters` permits only `display_name` and `sol3_phase`, so email and password params are ignored. The `email` and `encrypted_password` columns stay for a few older accounts and are unused.
- Guests: `CurrentPlayer#current_guest` stores a UUID in `cookies.permanent[:guest_token]`. `current_player` is the signed-in `User` or a `Guest` (`app/models/guest.rb`, not a table); both include `InventoryOwner`, so services take either. A guest's SOL3 phase is a cookie. On a provider sign-in (and only then), `Users::OmniauthCallbacksController#claim_guest_data` runs `GuestDataClaim` (see [Guest User System](#guest-user-system)) and clears both cookies.
- `PlanLoading#load_current_plans` is the single place that scopes plans to the current user or guest; always go through it (or `current_player.plans`) instead of `Plan.find`.
- Only settings, API keys, linked providers and the Farming Advisor (`OptimizersController#advise`, a paid model call) require `authenticate_user!`; everything else works for guests.

## Background infrastructure

Solid Cache, Solid Queue and Solid Cable are installed (`config/cache.yml`, `queue.yml`, `cable.yml`, `recurring.yml`). In production all four databases (`primary`, `cache`, `queue`, `cable`) point at the same `DATABASE_URL`. The one application job is `FarmingAdviceJob`. Production uses the in-process `:async` ActiveJob adapter unless `SOLID_QUEUE_IN_PUMA` is set (then `:solid_queue`), because Solid Queue only processes jobs when a worker runs; this keeps the advisor working with no extra Render configuration. Solid Cable is installed (Rails 8 default, and the transport Turbo Stream broadcasts would use) but nothing uses it yet. Rack::Attack uses `Rails.cache`.

## How this scales

The live site is one small server, which is enough today. Nothing a visitor needs is kept on that server, so a second one could run beside it:

- **Sessions** are encrypted cookies, and plans and inventories are in PostgreSQL. Any server can answer any request.
- **Cache, rate limits and the daily advisor count** are in Solid Cache, which is in the same database, so all servers share them.
- **Jobs** run in the server's memory today, which is fine for one server and short jobs. With `SOLID_QUEUE_IN_PUMA` set they wait in the same database instead, and one worker claims each job, whichever server it runs on.
- **No uploads are stored**, and images ship with the app.

Before adding a second server:

- Give every server the same `RAILS_MASTER_KEY`, or sessions from one fail on the other.
- Migrations and seeds run when a server starts. Move them to one step before the servers start.
- Count the database connections: each server opens its own pools. Neon's pooled address helps, but migrations need the direct one.
- Set `SOLID_QUEUE_IN_PUMA`. Without it, a job waiting in a server's memory is lost when that server restarts.

The database is the part that would fill up first, because the cache, jobs and data share it. Moving the cache to its own database is the first step then.

## Frontend

Importmap + Stimulus (`app/javascript/controllers/`), hand-written plain CSS in `app/assets/stylesheets/` (no CSS framework and no build step), served by Propshaft. Tailwind was removed in v1.3.0; see [Stylesheets](#stylesheets). Static art lives in `public/images/{materials,resonators,weapons,forte,textures}`. `allow_browser versions: :modern` is on in `ApplicationController`.

### Views and partials

- Partials are components: each starts with a strict-locals comment (`<%# locals: (plan:, materials_lookup:) %>`) and never reads controller instance variables; templates pass data in explicitly. `test/views/partials_test.rb` enforces both.
- Shared building blocks live in `app/views/shared/`: `_modal` (the Turbo Frame modal shell, used with `render layout: "shared/modal", locals: { container_class:, content_class:, close_on_esc: } do`), `_material_icon` and `_subject_portrait`.
- Templates are still bound to their controller, so they may read `@ivars` and pass them down as locals.
- Collections are rendered with `render partial: ..., collection: ..., as: ..., locals: {...}` so shared locals reach every item.

### Stylesheets

`stylesheet_link_tag :app` serves every file under `app/assets/stylesheets/`, one `<link>` per file in path order, with no build step.

- `base/reset.css`: browser reset (adapted from Tailwind's preflight, MIT) inside `@layer base`. Layered rules always lose to unlayered ones, so any normal rule in this app overrides the reset regardless of specificity or load order.
- `base/tokens.css`: design tokens (`:root` custom properties: fonts and the Catppuccin palette). Use `var(--ctp-*)` instead of literal colors.
- `base/global.css`: element defaults (`body`, inputs, `code`) and shared helpers (`.hidden`, `.container`, `main.no-scroll`).
- `<feature>/<component>.css`: one file per component or page (`plans/`, `inventory_items/`, `optimizers/`, `devise/`, `layouts/` incl. `flash.css` and `form_errors.css`, `pages/`, `dashboards/`).
- Web fonts are loaded by `<link>` tags in `app/views/layouts/_fonts.html.erb` (rendered by both layouts), not by CSS `@import`, so the browser can fetch them in parallel.

Because all sheets are global and unscoped, prefix class names with their component (`plan-card-*`, `optimizer-*`) and avoid bare element selectors outside `base/`. There is no utility-class framework: add a named class next to the component CSS instead. A rule that is only referenced from CSS is dead; classes built in Ruby (for example `rarity-bg-<n>` in `InventoryItemsHelper`) are not, so search the helpers before deleting.

## Design decisions

The sections below were originally in the README.


## Service Objects for Business Logic
Complex calculations live in services, not controllers or models:
- **AscensionPlanner:** The steps both planners share: validation, EXP, ascension costs and material lookup
- **ResonatorAscensionPlanner:** Character upgrade cost calculation
- **WeaponAscensionPlanner:** Weapon upgrade cost calculation
- **SynthesisService:** Inventory reconciliation, synthesis detection, and full chain coverage calculation
- **FarmingData:** Materials, drop rates and inventory for one player, read once and shared by repeated optimizer runs
- **PlanWhatIf:** What the optimizer would show if one selected plan changed, run on a copy that is never saved
- **FinishSooner:** Lists the small target changes that save the most time
- **FarmingRoute:** The optimizer's run counts: crafting within a forgery set, side drops of boss, weekly and forgery runs, then simulations for the rest
- **WaveplateSummaryService:** The API's waveplate summary: what one plan still needs, estimated one material at a time, without crafting or side drops
- **OptimizerService:** Reconciles a plan against inventory and estimates farming runs and Waveplates per deficit material (the site's optimizer and `GET /api/v1/optimizer`)
- **RunLog:** The average drops of a number of runs, and adding the corrected numbers to the inventory
- **FarmingPriorityService:** Ranks farming source types by material breadth and waveplate efficiency
- **FarmingAdvisorService:** Injects optimizer context into a structured prompt and returns a plain-English farming recommendation
- **LlmClient:** Thin wrapper around RubyLLM with a timeout and graceful fallback (`FALLBACK_MESSAGE`, `fallback?`) on any error

This keeps controllers thin and logic testable.

## JSONB for Plan Caching
Plans store requirements as JSONB in a single `plan_data` field:
```ruby
plan_data: {
  "input": { "current_level": 1, "target_level": 90, ... },
  "output": { "1": 2500000, "5": 46, "12": 4, ... }
}
```

Trade-off: a normalized plan_materials table would make individual materials queryable,
but since requirements are computed once and read as a whole, JSONB caching avoids
unnecessary schema complexity.

The snapshot is deliberately not recomputed on read: game data does not change, so a plan only goes stale when a calculation bug is fixed. `PlanRecomputer` (`bin/rails plans:recompute`, dry run by default) rebuilds `output` from the stored `input` for exactly that case.

## Polymorphic Associations
Plans can belong to either a Resonator or Weapon via polymorphic association:
```ruby
class Plan < ApplicationRecord
  belongs_to :subject, polymorphic: true
end

class Resonator < ApplicationRecord
  has_many :plans, as: :subject
end
```

Characters and weapons have different upgrade paths but share identical plan CRUD operations.

## Guest User System
Unauthenticated users can try the planner via secure UUID tokens stored in cookies:
```ruby
# Plan validation
validate :must_have_owner
def must_have_owner
  if user_id.blank? && guest_token.blank?
    errors.add(:base, "Plan must belong to user or guest")
  end
end
```

A visitor can use the whole loop (plan, inventory, optimizer, log a run, level up) before deciding to sign in.

The guest cookies are HttpOnly (and Secure in production), and are sent again with the same values at most once a day.

`Guest` refuses a blank or malformed token, because a blank one would match every account's rows. On sign-in `GuestDataClaim` moves plans (except subjects the account already plans), fills an unset SOL3 phase, and moves the inventory only into an account that has none: two inventories cannot be added up safely, so an account's own numbers always win and the user is told.

Cleanup: `GuestDataPruner` deletes a guest's plans and inventory together once neither changed for 90 days. A visit counts, because `CurrentPlayer#note_visit` touches the rows at most once a day. The free host has no scheduler, so the first page view of each day enqueues `GuestDataCleanupJob` (production only, `config.x.guest_cleanup`; one process wins through a `Rails.cache` key). It runs after the action, and any page view with a guest cookie counts as a visit, so a returning guest is marked as seen first. It starts on 2027-04-15 (`STARTS_ON`), once visits have been counted for more than 90 days. If the move at sign-in fails, the person is still signed in and the guest cookie stays, so the next sign-in tries again. Rows that belong to an account are never touched. Deleting runs in one repeatable read transaction, so a visit or save during the cleanup cancels it.

One plan per subject is enforced by a validation scoped to `user_id` for signed-in users and to `guest_token` for guests. Scoping guests by `user_id` alone would not work: every guest has a nil `user_id`, so one guest's plan would block all other guests from planning the same subject. The unique database index only covers `user_id` rows (Postgres treats NULLs as distinct), so guest uniqueness relies on the validation.

## Turbo Streams for Real-Time Updates
Saving one quantity answers with a Turbo Stream that replaces only the cards it can change, without a page reload: the whole set when the material belongs to one (3:1 crafting links its tiers), every EXP item of the same type, or else just its own card. `InventoryItemsController#counted_together?` decides which, and the needs and crafting results on the cards are worked out again first.

## SHA-256 API Token Hashing
API tokens are hashed with SHA-256 before storage. The plaintext token is generated once, shown to the user, and never stored:

```ruby
before_create :generate_token

def generate_token
  @raw_token = "pt_#{SecureRandom.urlsafe_base64(32)}"
  self.token = Digest::SHA256.hexdigest(@raw_token)
end
```

Authentication hashes the incoming bearer token and looks up the digest:

```ruby
api_key = ApiKey.find_by(token: Digest::SHA256.hexdigest(token))
api_key&.touch(:last_used_at)
```

A database leak exposes only digests. `last_used_at` is updated on every successful authentication so inactive keys can be identified for future auto-revocation.

## 404 Instead of 403 for Non-Owner Resources
Plan queries are scoped to the current user before the lookup in both the web and API controllers:

```ruby
# Web: scoped via load_current_plans helper
def set_plan
  @plan = load_current_plans.find(params[:id])
end

# API: scoped directly to current_user
plan = @current_user.plans.find(params[:id])

# BaseController rescues the result
rescue_from ActiveRecord::RecordNotFound, with: :handle_not_found
```

If a plan exists but belongs to another user, the scoped query raises `RecordNotFound` and returns 404. Returning 403 would confirm the resource exists and leak information about other users' data. 404 prevents enumeration.

## Inventory import and export

`InventoryExporter` lists every material with the user's quantity (zero when none); `InventoryExportsController` serves it as CSV or as the API's flat key => quantity JSON. `InventoryImporter` applies a file: `InventoryTable` parses CSV (header optional, comma/semicolon/tab, quoted fields; written by hand because Ruby 3.4 no longer bundles a CSV library) or JSON (flat map or list of entries), materials are matched by `snake_case_name` or normalized name, quantities must be whole numbers up to 2,000,000,000, and valid rows are applied in one `upsert_all` while the rest are reported and skipped. Limits: 1 MB, 5,000 rows, `imports/ip` throttle (20 POSTs per hour). `InventoryImportsController` renders the result on the same page.

## Sharing a plan

`plans.share_token` (128 bits from `SecureRandom.urlsafe_base64(16)`, unique index) makes a plan readable at `/p/<token>` (`SharedPlansController`, no sign-in, token format enforced by the route). `PlanSharesController` is the owner's side (dialog, create, stop) and finds the plan through the owner's own list, so another user's plan is a 404. The public page shows the subject and material totals only, never the owner or the inventory, sends `X-Robots-Tag: noindex` plus a robots meta tag, `Cache-Control: no-cache` (a stopped link must stop working at once) and Open Graph tags for previews; `/p/` is disallowed in `robots.txt` and throttled (`shared/ip`, 60 a minute). The link always uses the canonical host. `Plan#share!`/`#unshare!` use `update_columns`, so sharing works even for a plan that would fail validation.

## Leveling up a plan

"I leveled this up" (`PlanLevelUpsController`, `PlanLevelUp`) runs the planner from the current levels to the reached ones, passes that cost to `InventoryDeduction`, and stores the plan again with the reached levels as its start. The preview carries a token over the plan and the quantities it showed. Confirming locks the plan and every material in the inventory (so a row a save is still adding is seen), recomputes, and refuses a token that no longer matches, so a double submit, or a confirm after the plan or those quantities changed, is refused. A plan that is gone answers with a 404 dialog, the same as another person's plan. A finished plan is deleted, because a plan with nothing to do is not valid for the planner.

## Logging a run

"Log a run" (`InventoryRunsController`, `RunLog`) is under the optimizer results. A place is a source id, or `<id>-credit`, `<id>-resonator_exp` or `<id>-weapon_exp` for a simulation, because a run there gives only the reward chosen. The preview shows the place's averages (`DropRate.averages`) at the player's SOL3 phase times the runs (1 to 50), rounded once per material, half up; every number can be corrected. An EXP simulation also lists Shell Credit at 0, since no rate for it is known. Confirming locks the listed rows and adds to what they hold then. The preview's token covers the place and the owned quantities shown, so a repeat, or a confirm after those changed, adds nothing. A bad entry sends the same token back, so correcting a typo on an old form cannot add the runs twice. Runs themselves are not stored, and the Waveplate bank is not changed.

**Inventory row order.** Every writer locks and writes inventory rows in ascending `material_id` (`InventoryOwner`), so two saves at the same moment wait for each other instead of deadlocking. `lock_inventory` creates a missing row at 0, because a row that does not exist cannot be locked; a refused run or level-up rolls those rows back. `GuestDataClaim` (guest, then account) and `PlanLevelUp` lock every material before deciding anything. `Guest#touch` updates the existing rows under an ordered lock, and `GuestDataPruner` locks by guest and material before deleting.

## Plan priority

`plans.position` orders a user's (or a guest's) plans: `Plan.by_priority` sorts by `COALESCE(position, 0)`, then creation time, so plans from before priorities existed come first in their old order. New plans are placed last (`before_create`). `PlanLoading#load_current_plans` returns plans in this order, so the planner, the optimizer's selection and the advisor all agree. `PlansController#move` calls `PlanReorderer`, which swaps neighbours and rewrites positions as 1..n, and answers with a Turbo stream that re-renders the list (`plans/_list`), announces the move in the flash live region and puts focus back on a move button (the opposite arrow when the plan reached an end, because the pressed one is then disabled). With two or more plans the optimizer adds `PlanPriorityBreakdown` (the optimizer run on 1, 1+2, 1+2+3, ... plans, giving each plan's extra Waveplates and the running regeneration time; a later plan's side drops can save simulation runs, so running totals are lowered to the smallest later one and steps are never negative; capped at 12 plans) and the advisor prompt lists the plans in order; a single plan's prompt is unchanged.

## Quick entry

`InventoryQuickEntryList` builds the page (the materials the user's plans need, or all of them when there are no plans or `?all=1`, grouped by category in game order, with owned and needed totals); `InventoryBulkUpdater` saves the form all-or-nothing (blank means zero, `QuantityParser` accepts `1,200` and `25k`, the first bad entry set is returned with messages and nothing is written). Each field also posts the value it was shown with: a field still equal to it is not saved, and if an edited field's number changed elsewhere meanwhile, nothing is saved and the current number is shown; saving again goes through. `quick_entry_controller.js` moves focus with Enter, Shift+Enter and the arrow keys and saves with Ctrl/Cmd+Enter. Only known material ids are read from the params.

## Turbo frames

The layout owns two frames: `main_content` (wraps the page) and `modal` (the dialog host). Views must not add their own. Full pages call `main_content_frame` (`ApplicationHelper`), which adds the frame only for Turbo frame requests, since those are rendered without the layout; on a full load the layout's frame is the only one. Turbo streams that replace `main_content` carry a frame because they replace the element itself; to close a dialog from a stream use `turbo_stream.update "modal", html: ""` (never `replace`, which would delete the host). `test/integration/main_content_frame_test.rb` checks one frame and no repeated ids.

## Colors and contrast

Text colors come from `var(--ctp-*)` tokens in `base/tokens.css`. `--ctp-overlay0` is deliberately lighter than stock Catppuccin (`#878ca5` instead of `#6c7086`) so muted text passes WCAG AA (4.5:1) on `base`, `mantle` and `crust`; on `surface0` or lighter backgrounds use `--ctp-overlay2` or lighter. The axe system tests enforce contrast on the main pages, so a new low-contrast pairing fails CI.

## Modals

`shared/_modal` is the one dialog shell (`role="dialog"`, `aria-modal`, close button). `modal_controller.js` names the dialog after its first heading, moves focus in on open, traps Tab and Shift+Tab, closes on Escape or outside click, and returns focus to the opener when the dialog is removed (closed, or replaced by a Turbo response). Do not put a `<header>` element inside a dialog: it counts as a second banner landmark. Covered by `test/system/accessibility_test.rb`.

## Onboarding

Guidance appears where the user is stuck, with no stored onboarding state. `OnboardingChecklist` (`app/services/onboarding_checklist.rb`) derives three steps from the user's data (SOL3 phase set, a plan exists, some inventory above zero); the dashboard shows the card until all are done. "Hide" is remembered in the browser (`dismissible` Stimulus controller with `persist` and its own key, in `localStorage`; if storage is blocked the card simply returns). The planner empty state is always rendered and hidden by CSS (`.plans-container:has(.plan-card)`) so create and delete need no stream updates; the inventory hint shows while no item is above zero; the optimizer shows a hint with no plans, and another when a plan is selected but the inventory is empty. New OAuth accounts get a welcome flash naming their username.

## Security headers

`config/initializers/content_security_policy.rb` sends an enforcing policy: same-origin by default, scripts only from the app or with the per-request nonce (importmap tags get it automatically, so there is no inline-script allowance and inline event handlers are not allowed; forms that submit on change use the `auto-submit` Stimulus controller), styles allow inline because views use `style=` attributes, plus Google Fonts for CSS and font files, no plugins, no framing (`frame-ancestors 'none'`). `form-action` is deliberately unset: browsers apply it to redirects after a form post and it would block the hand-off to Google or Discord. `Permissions-Policy` (set in `config/application.rb`, because the Rails DSL still emits the old `Feature-Policy`) disables camera, microphone, geolocation, payment and USB. Anything new that loads from another host (an analytics script, an image CDN) must be added to the policy; `test/system/content_security_policy_test.rb` loads the main pages in Chrome and fails on any violation.

The page that shows a new API key is sent with `no-store`. `ParamLimits` (web and API) answers 400 to a value no form sends (over 2,000 bytes, a null byte or a number beyond 64 bits), and sign-in values and pasted inventories are filtered out of the logs.

## Rack::Attack Rate Limiting
The IP limits are keyed by the visitor's address (an IPv6 /64 counts as one). In production `ClientAddress` (`lib/middleware/client_address.rb`), the first middleware, sets that address for Rack::Attack, Rails and the log.

The throttles below, plus `plans/create/ip` (60 POSTs per hour on `/app/planner`; guests need no account, so this stops one client filling the database by dropping its cookie), `imports/ip` (20 inventory import POSTs per hour), `guest-quick-entry/ip` (30 Quick entry saves per hour without an account), `guest-inventory/ip` (300 inventory saves of any kind per hour without an account), `shared/ip` (60 shared-plan page requests per minute), a safelist for `/up` (no throttling or counting, since counters are database writes) and `oauth/ip` (20 requests per minute per IP on `/users/auth/*`, covering both the request and callback phases). A JSON body over 256 KB is refused with a 413 before it is read, and Thruster refuses any body over 2 MB (`MAX_REQUEST_BODY` in the `Dockerfile`). Two separate throttles with different strategies:

```ruby
# General: catch scrapers and misconfigured clients
throttle("req/ip", limit: 300, period: 5.minutes) do |req|
  req.client
end

# API: keyed by the SHA-256 digest of the token, not IP and never the raw token
throttle("api/token", limit: 60, period: 1.minute) do |req|
  if req.path.start_with?("/api")
    request = ActionDispatch::Request.new(req.env)
    header = request.authorization
    if header
      token = begin
        ActionController::HttpAuthentication::Token.token_and_options(request)&.first
      rescue ArgumentError # bad bytes, or pairs Rails cannot split
        nil
      end
      Digest::SHA256.hexdigest(token.presence || header)
    end
  end
end
```

The API throttle keys on the SHA-256 digest of the bearer token so each consumer gets an independent bucket. The token is read with the Rails parser the API controller uses, so writing one key another way (`Token token="..."`, extra parameters or spaces) does not start a new bucket; a header the parser cannot read is keyed as it was sent. One abusive client cannot affect others on the same network. The discriminator becomes part of the cache key, and Solid Cache stores keys readably (`solid_cache_entries.key` is a `bytea` column), so never use a secret, a raw token or other personal data as a discriminator. (The IP throttles still put an IP address in their keys.) The throttled responder returns JSON for `/api/` routes and plain text elsewhere.

## LLM Context Injection
The Farming Advisor does not rely on the model's game knowledge. Live player data is injected into the system prompt: deficits, farming priority ranking, synthesis chain coverage across all tiers, and SOL3 phase. The model is instructed to reason only over those numbers:

```ruby
FarmingAdvisorService.call(
  results: @results,
  farming_priority: @farming_priority,
  chain_coverage: @chain_coverage
)
```

`SynthesisService#chain_coverage` pre-computes craftable units bottom-up across the full material tier chain before the prompt is built. The model receives a number, not a reasoning problem. This keeps recommendations grounded in the player's actual data rather than generic game advice.

## LlmClient as a Thin Wrapper
`FarmingAdvisorService` does not call RubyLLM directly. All provider interaction goes through `LlmClient`, which handles timeouts, rate limits, and unexpected errors:

```ruby
def self.ask(prompt)
  Timeout.timeout(20) do
    RubyLLM.chat.ask(prompt).content
  end
rescue Timeout::Error, RubyLLM::RateLimitError, RubyLLM::ContextLengthExceededError
  "Advisor is temporarily unavailable. Check your farming priority ranking above for recommendations."
rescue => e
  Rails.logger.error("LlmClient error: #{e.class} #{e.message}")
  "Advisor is temporarily unavailable. Check your farming priority ranking above for recommendations."
end
```

`FarmingAdvisorService` has no direct dependency on RubyLLM. The model is configured in the RubyLLM initializer, not hardcoded in the client.

## Async Turbo Frame for LLM
The Farming Advisor loads via a dedicated `advise` route rendered into a Turbo Frame with a `src`:

```erb
<%= turbo_frame_tag "farming-advisor", src: optimizer_advise_path do %>
  <%# pulsing loading indicator %>
<% end %>
```

The frame fires a separate request to `optimizer_advise_path` after the optimizer results render. The LLM call happens in that request, so farming priority and material breakdown are never blocked by the 20-second timeout window.
