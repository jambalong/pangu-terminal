# Feature Map

Which test proves which user-facing feature. Used by the `verify` skill to pick checks, and kept honest by `test/feature_map_test.rb`, which fails if a controller is missing here or has no Routes entry, a listed controller or route no longer exists, or a listed test file does not exist.

"User-level" is the test that drives the feature the way a person would (a system test in Chrome, or a request test through the real stack). A dash means there is none yet.

| Feature | Routes | Controller | Proven by | User-level |
| --- | --- | --- | --- | --- |
| Home, user manual, privacy | `/`, `/user-manual`, `/privacy` | `pages_controller` | `test/controllers/pages_controller_test.rb`, `test/integration/semantic_layout_test.rb` | `test/system/user_manual_test.rb`, `test/system/accessibility_test.rb` |
| OAuth sign-in | `/sign-in`, `/users/auth/*` | `users/omniauth_callbacks_controller` | `test/controllers/users/omniauth_callbacks_controller_test.rb`, `test/controllers/users/sessions_and_signup_test.rb` | `test/system/oauth_sign_in_test.rb` |
| Sign out everywhere | `/settings/sessions` | `user_sessions_controller` | `test/controllers/user_sessions_controller_test.rb` | `test/system/sign_out_everywhere_test.rb` |
| Settings, delete account | `/settings` | `users/registrations_controller` | `test/controllers/users/registrations_controller_test.rb` | - |
| Linked sign-in providers | `/app/identities/:id` | `identities_controller` | `test/controllers/identities_controller_test.rb`, `test/models/user_limits_concurrency_test.rb` | - |
| Dashboard | `/app` | `dashboards_controller` | `test/controllers/dashboards_controller_test.rb` | `test/system/onboarding_test.rb` |
| Guest access (no account) | all of `/app` except API keys and the advisor | `application_controller` | `test/models/guest_test.rb`, `test/services/guest_data_claim_test.rb`, `test/controllers/application_controller_test.rb`, `test/integration/guest_cookie_test.rb` | `test/system/guest_access_test.rb` |
| Guest SOL3 phase | `/app/sol3-phase` | `sol3_phases_controller` | `test/controllers/sol3_phases_controller_test.rb` | `test/system/guest_access_test.rb` |
| Guest data cleanup | first page view of the day | `application_controller` | `test/jobs/guest_data_cleanup_job_test.rb`, `test/services/guest_data_pruner_test.rb` | - |
| Planner (create, edit, delete, move) | `/app/planner/*` | `plans_controller` | `test/controllers/plans_controller_test.rb`, `test/forms/`, `test/services/` | `test/system/user_journey_test.rb` |
| Plan priority breakdown | planner and optimizer views | `plans_controller` | `test/controllers/plan_priority_controller_test.rb` | - |
| "I leveled this up" | `/app/planner/:id/level-up` | `plan_level_ups_controller` | `test/controllers/plan_level_ups_controller_test.rb`, `test/services/plan_level_up_test.rb`, `test/services/inventory_deduction_test.rb` | `test/system/level_up_test.rb` |
| Plan sharing (owner) | `/app/planner/:id/share` | `plan_shares_controller` | `test/controllers/plan_shares_controller_test.rb` | - |
| Shared plan (public link) | `/p/:token` | `shared_plans_controller` | `test/controllers/shared_plans_controller_test.rb` | - |
| Inventory list and edit | `/app/inventory/*` | `inventory_items_controller` | `test/controllers/inventory_items_controller_test.rb` | `test/system/inventory_filter_test.rb` |
| Log a run | `/app/inventory/runs`, `/app/inventory/runs/new` | `inventory_runs_controller` | `test/controllers/inventory_runs_controller_test.rb`, `test/services/run_log_test.rb` | `test/system/log_run_test.rb` |
| Inventory quick entry | `/app/inventory/quick` | `inventory_quick_entries_controller` | `test/controllers/inventory_quick_entries_controller_test.rb` | `test/system/accessibility_test.rb` (quick entry test) |
| Inventory export | `/app/inventory/export` | `inventory_exports_controller` | `test/controllers/inventory_exports_controller_test.rb` | - |
| Inventory import | `/app/inventory/import` | `inventory_imports_controller` | `test/controllers/inventory_imports_controller_test.rb` | `test/system/inventory_import_test.rb` |
| Ways to finish sooner | `/app/optimizer/finish-sooner` | `optimizers_controller` | `test/services/finish_sooner_test.rb`, `test/services/plan_what_if_test.rb`, `test/controllers/optimizers_controller_test.rb` | `test/system/finish_sooner_test.rb` |
| Optimizer and Farming Advisor | `/app/optimizer/*` | `optimizers_controller` | `test/controllers/optimizers_controller_test.rb`, `test/services/optimizer_service_test.rb`, `test/services/farming_route_test.rb`, `test/jobs/` | `test/system/user_journey_test.rb` |
| API keys (read only, or read and write) | `/app/api_keys` | `api_keys_controller` | `test/controllers/api_keys_controller_test.rb`, `test/controllers/api/v1/write_access_test.rb`, `test/models/user_limits_concurrency_test.rb` | `test/system/api_keys_test.rb` |
| API: list, one plan, create, update, delete, reconciliation, waveplate summary | `/api/v1/plans*` | `api/v1/plans_controller` | `test/controllers/api/v1/plans_controller_test.rb`, `test/controllers/api/v1/plan_update_test.rb`, `test/controllers/api/v1/waveplate_summary_test.rb` | same (request tests) |
| API: inventory | `/api/v1/inventory` | `api/v1/inventory_controller` | `test/controllers/api/v1/inventory_controller_test.rb`, `test/controllers/api/v1/inventory_update_test.rb` | same (request tests) |
| API: materials | `/api/v1/materials` | `api/v1/materials_controller` | `test/controllers/api/v1/materials_controller_test.rb` | same (request tests) |
| API: optimizer | `/api/v1/optimizer` | `api/v1/optimizer_controller` | `test/controllers/api/v1/optimizer_controller_test.rb`, `test/services/optimizer_service_test.rb` | same (request tests) |
| API: names for plans | `/api/v1/subjects` | `api/v1/subjects_controller` | `test/controllers/api/v1/subjects_controller_test.rb` | same (request tests) |
| API: profile | `/api/v1/profile` | `api/v1/profile_controller` | `test/controllers/api/v1/profile_controller_test.rb` | same (request tests) |
| API auth, 404 fallback, bad input, rate limits | `/api/v1/*` | `api/v1/base_controller` | `test/controllers/api/v1/plans_controller_test.rb`, `test/controllers/api/v1/input_handling_test.rb`, `test/integration/rate_limiting_test.rb`, `test/deployment_config_test.rb`, `test/middleware/client_address_test.rb`, `test/integration/malformed_request_test.rb` | same (request tests) |
| Security headers, CSP | all pages | `application_controller` | `test/integration/security_headers_test.rb`, `test/controllers/application_controller_test.rb`, `test/integration/log_filter_test.rb`, `test/integration/malformed_request_test.rb` | `test/system/content_security_policy_test.rb` |

## Gaps

Rows with a dash in the last column have no user-level test. Settings and delete account has none: the user journey only saves the SOL3 phase from the dashboard, and the accessibility and CSP tests only load `/settings`. Request tests cover their ownership and response shape, but nothing drives them in a browser. Close these gaps where system tests can run. (On the maintainer's WSL2 machine they run with `BROWSER_PATH=$HOME/.local/chrome-for-testing/chrome-linux64/chrome`.)

Docs for each area: `docs/API.md` (API), `docs/ARCHITECTURE.md` (everything else), `docs/TESTING.md` (test layout).
