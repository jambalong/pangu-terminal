# REST API

Source of truth: `config/routes.rb` (`namespace :api / :v1`) and `app/controllers/api/v1/*`. Serializers live in `app/serializers/`.
Base URL (production): `https://panguterminal.ambalong.dev`. All paths below are prefixed with `/api/v1`.


Pangu Terminal exposes a versioned REST API for developer access to plans and inventory data.

## Authentication

All endpoints require a bearer token in the Authorization header.

```
Authorization: Bearer <your_api_token>
```

Tokens are issued per user via API keys tied to a user account. Each user can hold up to 3 active keys. Keys can be revoked at any time.

### Read only, or read and write

A key is **read only** unless **Read and write** is chosen when it is created. This cannot be changed later; make a new key. Keys made before this choice existed are read only.

A read-only key may send `GET` and `HEAD`. Anything else (`POST /plans`, `PATCH /plans/:id`, `DELETE /plans/:id`, `PATCH /inventory`, `PATCH /profile`) is refused before anything is looked up:

**Response 403 Forbidden**
```json
{ "error": "This API key is read only" }
```

Writes have no undo or history. A leaked read-and-write key can overwrite the inventory and delete plans, so revoke it in Settings, and use **Export JSON** on the inventory page as a backup.

## Rate Limiting

Requests are rate limited to 60 requests per minute per API key. Exceeding this returns:

**Response 429 Too Many Requests**
```json
{ "error": "Rate limit exceeded. Try again later." }
```

## Endpoints

### GET /api/v1/plans

Returns all plans belonging to the authenticated user.

```bash
curl https://panguterminal.ambalong.dev/api/v1/plans \
  -H "Authorization: Bearer <token>"
```

**Response 200 OK**
```json
[
  {
    "id": 28,
    "subject_name": "Aemeath",
    "subject_type": "Resonator",
    "configuration": {
      "current_level": 1,
      "target_level": 90,
      "current_ascension_rank": 0,
      "target_ascension_rank": 6,
      "current_skill_levels": { "basic_attack": 1, "...": "..." },
      "target_skill_levels": { "basic_attack": 10, "...": "..." },
      "forte_node_upgrades": {
        "basic_attack": { "stat_bonus_tier_1": true, "stat_bonus_tier_2": true },
        "...": "..."
      }
    },
    "requirements": {
      "shell_credit": 3053282,
      "basic_resonance_potion": 2438,
      "...": "..."
    },
    "created_at": "2026-03-07T07:54:16.368Z",
    "updated_at": "2026-03-07T07:54:24.368Z"
  },
  "..."
]
```

---

### GET /api/v1/plans/:id

One of your plans, in the same shape as an item of `GET /api/v1/plans` (see the `POST /api/v1/plans` response below).

```bash
curl https://panguterminal.ambalong.dev/api/v1/plans/29 \
  -H "Authorization: Bearer <token>"
```

**Response 200 OK**: one plan object. A plan id that is not yours is a 404 `{ "error": "Record not found" }`.

---

### POST /api/v1/plans

Creates a new plan for the authenticated user. Needs a read-and-write key. [`GET /api/v1/subjects`](#get-apiv1subjects) lists the names it accepts.
```bash
curl -X POST https://panguterminal.ambalong.dev/api/v1/plans \
  -H "Authorization: Bearer <token>" \
  -H "Content-Type: application/json" \
  -d '{
    "subject_type": "Weapon",
    "subject_name": "Kumokiri",
    "current_level": 1,
    "target_level": 90,
    "current_ascension_rank": 0,
    "target_ascension_rank": 6
  }'
```

**Response 201 Created**
```json
{
  "id": 29,
  "subject_name": "Kumokiri",
  "subject_type": "Weapon",
  "configuration": {
    "current_level": 1,
    "target_level": 90,
    "current_ascension_rank": 0,
    "target_ascension_rank": 6
  },
  "requirements": {
    "shell_credit": 1406960,
    "basic_energy_core": 2693,
    "lf_whisperin_core": 6,
    "...": "..."
  },
  "created_at": "2026-03-07T08:31:21.402Z",
  "updated_at": "2026-03-07T08:31:21.402Z"
}
```

Levels, ranks and skill levels must be whole numbers (`20`, `"20"` or `"20.0"`; `sol3_phase` follows the same rule); Forte nodes take `1`/`0` or `true`/`false`, as values or as text. Leave a field out to use the default. An unknown `subject_type` or a value such as `"3abc"`, `20.5` or a list returns 422; a `subject_name` that does not exist returns 404.

---

### PATCH /api/v1/plans/:id

Changes the targets or current levels of one of your plans and recalculates its materials. Needs a read-and-write key. Inventory is not touched (**Level up** on the site does that).

It takes the level, rank, skill and node fields of `POST /api/v1/plans`, with the same rules for values. A field left out keeps its value, and so does a blank one (`null` or `""`). The Resonator or weapon cannot change; sending the plan's own `subject_type` and `subject_name` is allowed. Unknown fields are ignored, as on `POST`, but a body that holds no known field (the level, rank, skill and node fields, `subject_type`, `subject_name`) is a 422: `{ "errors": ["Send at least one field to change, as a JSON object with Content-Type: application/json."] }`. So send JSON with `Content-Type: application/json`. An empty body or `{}` changes nothing and is a 200. Priority and the share link stay.

```bash
curl -X PATCH https://panguterminal.ambalong.dev/api/v1/plans/29 \
  -H "Authorization: Bearer <token>" \
  -H "Content-Type: application/json" \
  -d '{ "target_level": 50, "target_ascension_rank": 3 }'
```

**Response 200 OK**
```json
{
  "id": 29,
  "subject_name": "Kumokiri",
  "subject_type": "Weapon",
  "configuration": {
    "current_level": 1,
    "target_level": 50,
    "current_ascension_rank": 0,
    "target_ascension_rank": 3
  },
  "requirements": {
    "shell_credit": 240400,
    "basic_energy_core": 426,
    "lf_whisperin_core": 6,
    "...": "..."
  },
  "created_at": "2026-12-31T20:54:02.605Z",
  "updated_at": "2026-12-31T20:54:02.652Z"
}
```

A change that is not allowed is a 422 and leaves the plan as it was, for example `{ "errors": ["Target level 90 is above the maximum for rank 3 (60)."] }` or `{ "errors": ["The Resonator or weapon of a plan cannot change."] }`. A plan id that is not yours is a 404.

---

### DELETE /api/v1/plans/:id

Deletes one of your plans and ends its share link. Needs a read-and-write key.

```bash
curl -X DELETE https://panguterminal.ambalong.dev/api/v1/plans/29 \
  -H "Authorization: Bearer <token>"
```

**Response 204 No Content**, with no body. A plan id that is not yours is a 404.

---

### GET /api/v1/inventory

Returns the authenticated user's full inventory as a flat hash of material keys to quantities. The website's **Export JSON** download and **Import** form use this same shape. Materials with no recorded quantity return `0`.
```bash
curl https://panguterminal.ambalong.dev/api/v1/inventory \
  -H "Authorization: Bearer <token>"
```

**Response 200 OK**
```json
{
  "shell_credit": 120000,
  "basic_resonance_potion": 47,
  "cadence_seed": 0,
  "cadence_bud": 12,
  "...": "..."
}
```

---

### PATCH /api/v1/inventory

Sets quantities (it does not add) for the materials named; the rest stay. Needs a read-and-write key. The body is a JSON object in the shape `GET /api/v1/inventory` returns, sent with `Content-Type: application/json`. Quantities are whole numbers from 0 to 2000000000. Sending the same request again is safe.

```bash
curl -X PATCH https://panguterminal.ambalong.dev/api/v1/inventory \
  -H "Authorization: Bearer <token>" \
  -H "Content-Type: application/json" \
  -d '{ "shell_credit": 120000, "cadence_bud": 12 }'
```

**Response 200 OK**: the full inventory, as from `GET /api/v1/inventory`.
```json
{
  "shell_credit": 120000,
  "basic_resonance_potion": 0,
  "medium_resonance_potion": 0,
  "...": "..."
}
```

If any name or quantity is wrong, nothing is saved and every problem is listed:

**Response 422 Unprocessable Entity**
```json
{ "errors": ["shell_credit must be a whole number from 0 to 2000000000.", "nope is not a material key."] }
```

Also 422: an empty body or `{}` (`Name at least one material to set.`), and JSON that is not an object or a body that is not JSON, form data included (`Send a JSON object of material keys and quantities, with Content-Type: application/json.`). A name written twice is a 400.

---

### GET /api/v1/plans/:id/reconciliation

Returns each material's reconciliation for a specific plan. What you need, what you own, and what you can cover through synthesis.
```bash
curl https://panguterminal.ambalong.dev/api/v1/plans/1/reconciliation \
  -H "Authorization: Bearer <token>"
```

**Response 200 OK**
```json
{
  "shell_credit": {
    "needed": 25480,
    "owned": 30000,
    "satisfied": 30000,
    "deficit": 0,
    "fulfilled": true,
    "higher_rarity_contributed": false,
    "can_synthesize": 0
  },
  "basic_energy_core": {
    "needed": 39,
    "owned": 0,
    "satisfied": 39,
    "deficit": 0,
    "fulfilled": true,
    "higher_rarity_contributed": true,
    "can_synthesize": 0
  },
  "lf_whisperin_core": {
    "needed": 6,
    "owned": 2,
    "satisfied": 2,
    "deficit": 4,
    "fulfilled": false,
    "higher_rarity_contributed": false,
    "can_synthesize": 3
  },
  "...": "..."
}
```

| Field | Description |
| --- | --- |
| `needed` | Total quantity required by the plan |
| `owned` | Current inventory quantity |
| `satisfied` | Effective quantity after EXP cross-rarity equivalence is applied |
| `deficit` | Remaining shortfall after satisfaction is accounted for |
| `fulfilled` | `true` if the requirement is fully covered |
| `higher_rarity_contributed` | `true` if a higher rarity EXP equivalent contributed toward this requirement |
| `can_synthesize` | Additional units craftable from surplus lower-tier materials via 3:1 synthesis |

---

### GET /api/v1/subjects

The names `POST /api/v1/plans` accepts: Resonators first, then weapons, each by name. An entry can be sent to `POST /plans` as it is. Names you already have a plan for are included; posting one returns the 422 "already has a plan".

```bash
curl https://panguterminal.ambalong.dev/api/v1/subjects \
  -H "Authorization: Bearer <token>"
```

**Response 200 OK**
```json
[
  { "subject_type": "Resonator", "subject_name": "Aalto" },
  { "subject_type": "Resonator", "subject_name": "Aemeath" },
  "..."
]
```

---

### GET /api/v1/materials

Returns all materials with their farming source info. Materials with no waveplate source (e.g. ascension materials) return `"sources": []`
```bash
curl https://panguterminal.ambalong.dev/api/v1/materials \
  -H "Authorization: Bearer <token>"
```

**Response 200 OK**
```json
[
  {
    "material_key": "shell_credit",
    "display_name": "Shell Credit",
    "rarity": 3,
    "material_type": "credit",
    "sources": [
      {
        "name": "Simulation Training",
        "source_type": "simulation_challenge",
        "waveplate_cost": 40,
        "location": "Jinzhou, Huanglong",
        "region": "Huanglong"
      },
      "..."
    ]
  },
  "..."
]
```

---
### GET /api/v1/profile

The authenticated user's SOL3 phase, `null` when not set.

```bash
curl https://panguterminal.ambalong.dev/api/v1/profile \
  -H "Authorization: Bearer <token>"
```

**Response 200 OK**
```json
{ "sol3_phase": 3 }
```

---

### PATCH /api/v1/profile
Sets the authenticated user's SOL3 phase. Needs a read-and-write key. Required before using the `waveplate-summary` and `optimizer` endpoints.

```bash
curl -X PATCH https://panguterminal.ambalong.dev/api/v1/profile \
  -H "Authorization: Bearer <token>" \
  -H "Content-Type: application/json" \
  -d '{ "sol3_phase": 3 }'
```

**Response 200 OK**
```json
{ "sol3_phase": 3 }
```

---

### GET /api/v1/plans/:id/waveplate-summary

Returns materials with an active deficit that have at least one farmable waveplate source. Each material is estimated on its own: crafting and what other runs also give are not counted, so the sum differs from the web optimizer's total: higher at SOL3 phase 7, for example, and lower at phase 3, because Forgery materials that do not drop at the user's phase yet are left out while the optimizer counts runs to craft them. Requires SOL3 phase to be set via `PATCH /api/v1/profile`. For the site's total, use [`GET /api/v1/optimizer`](#get-apiv1optimizer).

```bash
curl https://panguterminal.ambalong.dev/api/v1/plans/1/waveplate-summary \
  -H "Authorization: Bearer <token>"
```

**Response 200 OK**
```json
{
  "shell_credit": {
    "deficit": 25480,
    "source_type": "simulation_challenge",
    "sources": ["B.1.N.G.O.", "Gladiator's Portrait", "Simulation Training"],
    "estimated_runs": 1,
    "waveplate_cost": 40
  }
}
```

---

### GET /api/v1/optimizer

The site's optimizer result for all your plans or for chosen ones: runs, Waveplates and time, counting 3:1 crafting and everything your runs give. Requires SOL3 phase to be set via `PATCH /api/v1/profile`.

| Parameter | Rule |
| --- | --- |
| `plan_ids` (optional) | `plan_ids=12,15` or `plan_ids[]=12&plan_ids[]=15`; duplicates count once. Left out: all plans. |
| `waveplate_bank` (optional, default 0) | The Waveplates you have now, a whole number from 0 to 240 |

```bash
curl "https://panguterminal.ambalong.dev/api/v1/optimizer?plan_ids=1&waveplate_bank=100" \
  -H "Authorization: Bearer <token>"
```

**Response 200 OK**
```json
{
  "plans": [ { "id": 1, "subject_name": "Kumokiri", "subject_type": "Weapon" } ],
  "sol3_phase": 7,
  "totals": { "estimated_runs": 12, "waveplate_cost": 700 },
  "time_needed": {
    "minutes": 3600, "days": 2, "hours": 12, "waveplate_bank": 100,
    "weekly_boss_runs": 0, "limited_by_weekly_claims": false
  },
  "places": [
    {
      "sources": [ "Inferno Rider" ],
      "source_type": "boss_challenge",
      "estimated_runs": 11,
      "waveplate_cost": 660,
      "waveplate_cost_per_run": 60,
      "materials": { "rage_tacet_core": { "deficit": 46, "from_other_runs": 0 } },
      "also_gives": { "shell_credit": 105600, "advanced_resonance_potion": 39, "advanced_energy_core": 39 }
    },
    {
      "sources": [ "Midnight Tempest" ],
      "source_type": "forgery_challenge",
      "estimated_runs": 1,
      "waveplate_cost": 40,
      "waveplate_cost_per_run": 40,
      "materials": { "storm_etched_stone": { "deficit": 1, "from_other_runs": 0 } },
      "also_gives": { "shell_credit": 4000 }
    }
  ],
  "no_extra_runs": { "shell_credit": { "deficit": 50000, "from_other_runs": 109600 } },
  "not_counted": {},
  "no_waveplate_source": { "mysterious_code": 2, "lf_whisperin_core": 6 }
}
```

| Field | Meaning |
| --- | --- |
| `plans` | The plans counted, in your priority order |
| `totals` | The site's "Total runs needed" and "Estimated cost" |
| `time_needed` | `minutes` is the total; `days` and `hours` are the same time in whole parts. `limited_by_weekly_claims`: the 3 weekly boss claims take longer than regenerating the Waveplates |
| `places` | One entry per farm that needs runs. `sources` are places that work equally well: use any one, the runs are not per source |
| `places[].materials` | What it is farmed for. `from_other_runs`: how much the other runs already give |
| `places[].also_gives` | What those runs give on top |
| `no_extra_runs` | Materials with a source that crafting or the other runs already cover |
| `not_counted` | `{ key: deficit }` that does not drop at your SOL3 phase yet, so the real cost is higher (the site's "Not counted") |
| `no_waveplate_source` | `{ key: deficit }` from the open world, quests and other rewards |

Every material still needed is in exactly one of `places`, `no_extra_runs`, `not_counted` and `no_waveplate_source`, and `places` add up to `totals`. The same sources can appear twice (Shell Credit runs and EXP runs are separate farms). With no plans, the lists are empty and the numbers are 0.

**Errors**

| Status | When |
| --- | --- |
| 401 | Missing, invalid or revoked token |
| 404 | A plan id that is not yours (the whole request) |
| 422 | `plan_ids must be a list of plan ids, such as 12,15`, `waveplate_bank must be an integer between 0 and 240`, or `SOL3 Phase not set. Use PATCH /api/v1/profile to set it.` |

---

## Error Responses

| Status | Meaning | Response |
| --- | --- | --- |
| 400 | Malformed JSON, bad encoding, parameters that cannot be read, or a value over 2,000 bytes, with a null byte or with a number beyond 64 bits | `{ "error": "<param message>" }` |
| 401 | Missing, invalid, or revoked token | `{ "error": "Unauthorized" }` |
| 403 | A read-only key on anything but `GET`/`HEAD` | `{ "error": "This API key is read only" }` |
| 404 | Record not found | `{ "error": "Record not found" }` |
| 406 | `Content-Type` or `Accept` is not a valid media type | `{ "error": "Invalid Content-Type or Accept header" }` |
| 413 | JSON body over 256 KB | `{ "error": "Request body is too large" }` |
| 422 | Unprocessable entity | `{ "error": "<validation error message>" }`, or `{ "errors": ["<message>", "..."] }` from `POST /plans`, `PATCH /plans/:id` and `PATCH /inventory` |
| 429 | Rate limit exceeded | `{ "error": "Rate limit exceeded. Try again later." }` |
| 500 | Internal server error | `{ "error": "Internal Server Error" }` |

## Notes

- All material keys are `snake_case` names resolved from internal material IDs.
- `subject_id` and `user_id` are intentionally omitted (internal implementation details).
- `guest_token` is intentionally omitted (sensitive internal field).
- Forte node upgrade values are booleans representing on/off toggles, not quantities.

## Implementation map

| Endpoint | Controller#action | Notes |
| --- | --- | --- |
| `GET /plans` | `Api::V1::PlansController#index` | `PlanSerializer` |
| `POST /plans` | `Api::V1::PlansController#create` | Builds a `PlanForm`; `subject_type` and number fields checked first (422); subject looked up by `subject_name`; planner `ValidationError`s become 422 (`errors` array, split on `\|`) |
| `GET /plans/:id` | `#show` | `PlanSerializer` |
| `PATCH /plans/:id` | `#update` | Under a row lock (`plan.with_lock`): `PlanForm.from_plan` with the sent fields, then `#save`; a body with no known field, another subject, bad values and planner errors are 422; a plan deleted meanwhile is 404 |
| `DELETE /plans/:id` | `#destroy` | 204 |
| `GET /plans/:id/reconciliation` | `#reconciliation` | `SynthesisService#reconcile` via `ReconciliationSerializer` |
| `GET /plans/:id/waveplate-summary` | `#waveplate_summary` | `WaveplateSummaryService`; 422 if user has no `sol3_phase` |
| `GET /optimizer` | `Api::V1::OptimizerController#show` | `OptimizerService` and `WaveplateTimeline` via `OptimizerSerializer`; 422 if user has no `sol3_phase` |
| `GET /inventory` | `Api::V1::InventoryController#index` | |
| `PATCH /inventory` | `Api::V1::InventoryController#update` | All or nothing; writes through `InventoryOwner#save_inventory`; `wrap_parameters false` |
| `GET /subjects` | `Api::V1::SubjectsController#index` | |
| `GET /materials` | `Api::V1::MaterialsController#index` | `MaterialSerializer` |
| `GET /profile` | `Api::V1::ProfileController#show` | |
| `PATCH /profile` | `Api::V1::ProfileController#update` | `sol3_phase` must be 1..8, else 422 |
| anything else under `/api/v1/*` | `BaseController#handle_not_found` | 404 JSON, no auth required |

## Auth and rate limiting internals

- Tokens: `pt_` + urlsafe base64; only the SHA-256 digest is stored in `api_keys.token`. Raw token is shown once at creation. Max 3 keys per user (`ApiKey#api_key_limit`). `last_used_at` is touched on each authenticated request.
- `api_keys.can_write` is false unless Read and write was chosen. `BaseController#authenticate_api_key!` answers 403 to any other method than `GET`/`HEAD` from such a key, so a new endpoint is covered; `test/controllers/api/v1/write_access_test.rb` checks every route.
- Keys are created and revoked in the web UI via `ApiKeysController` (`POST/DELETE /app/api_keys`), not through the API.
- Throttle: `config/initializers/rack_attack.rb` (`api/token`, 60/min keyed by the SHA-256 digest of the Authorization header token, so the raw token never reaches the cache). See [ARCHITECTURE.md](ARCHITECTURE.md#rackattack-rate-limiting).

## Known doc/code caveats

- Responses for `POST /plans` accept the same parameters as the web `PlanForm` (`PlanForm.permitted_params`), except `id` and `subject_id`: the subject is named with `subject_name`.
- A multipart body over Rack's limits (boundary too long, too many parts) sent to `POST /plans` is not answered with the JSON 400: `Rack::MethodOverride` reads it before any controller runs. `PATCH /profile` does answer 400.
- If you change a response shape, update this file, the `test/controllers/api/` tests, and the README summary.
