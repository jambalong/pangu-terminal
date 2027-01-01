# Game Data & Domain Guide

How *Wuthering Waves* concepts map onto this codebase, and how to update game data when a new patch lands. All game data is seeded from `db/seeds/`.

## Domain glossary

| Term | Meaning in the app |
| --- | --- |
| **Resonator** | Playable character (`resonators`): `element`, `weapon_type`, `rarity` (4 or 5). Rover variants are named `Rover-<Element>` and use `RoverAscensionCost` instead of `ResonatorAscensionCost`. |
| **Weapon** | `weapons`: `weapon_type` (Sword, Broadblade, Pistols, Gauntlets, Rectifier), `rarity`. |
| **Ascension rank** | 0..6. Caps level: rank 0 -> 20, 1 -> 40, 2 -> 50, 3 -> 60, 4 -> 70, 5 -> 80, 6 -> 90 (`ASCENSION_LEVEL_CAPS` in `AscensionPlanner`). |
| **Skills** | basic_attack, resonance_skill, forte_circuit, resonance_liberation, intro_skill (levels 1..10). |
| **Forte nodes** | Two stat-bonus / inherent-skill nodes per skill (`<skill>_node_1/2`), costs in `forte_node_costs` keyed by `node_identifier`. |
| **Material type** | Abstract kind (`credit`, `resonator_exp`, `weapon_exp`, `boss_drop`, `flower`, `enemy_drop`, `forgery_drop`, `weekly_boss_drop`). Cost tables speak in `(material_type, rarity)`; map tables resolve to a concrete material per Resonator/weapon. |
| **Rarity tier** | Materials rarity 1..5. Lower tiers synthesize 3:1 into the next tier within the same `item_group_id` (not for EXP potions or credits). |
| **EXP potions/cores** | Plans express EXP needs in rarity-2 terms, rounded up to whole items (33,300 EXP is 34), so a plan never comes up short; each part of levelling in parts rounds up, so each can need one item more than doing it in one go. Higher-rarity EXP items count via `exp_value` (`SynthesisService#owned_exp_in_units_of`). |
| **Waveplate** | Stamina resource. `sources.waveplate_cost` is per run. It regenerates 1 per 6 minutes and the bar caps at 240 (`WaveplateTimeline`, confirmed by the owner 2026-10-24). |
| **Synthesis** | 3 of one rarity craft into 1 of the next in the same set (enemy drops and forgery materials). It costs no Shell Credit (owner checked in game up to a 5-star forgery material, 2026-12-29). |
| **Weekly claims** | Weekly boss rewards can be claimed 3 times a week in total, not per boss, 60 Waveplates each; resets Monday 4 AM server time (player guides, 2026-12-29). Bosses in the overworld have no such limit. |
| **SOL3 phase** | 1..8 progression phase of the game's Sol-III world level, set per user (`users.sol3_phase`); selects which `drop_rates` rows apply. |
| **Lahai-Roi (LF) forgery sets** | Newer Resonators and weapons use a different set of weapon-type (forgery) materials (`WeaponTypeMaterial.region = "lahai_roi"` vs `"base"`): Broken Wing Polarizer (Sword), LF Carved Crystal (Broadblade), Incomplete Combustor (Pistols), LF Waveworn Shard (Gauntlets), Spliced String (Rectifier). Membership is **hard-coded** by name in `LAHAI_ROI_RESONATORS` (`db/seeds/01_resonators.rb`) and `LAHAI_ROI_WEAPONS` (`db/seeds/02_weapons.rb`); the seeds store it in the `region` column and the planners read that column. Despite the name, it now covers every post-3.0 Resonator that uses these sets, including the Mengzhou ones. |
| **Sierra Buffalo forgery sets** | The New Federation sets added in 4.0 (`region = "sierra_buffalo"`), one domain per weapon type: Midnight Reminiscence (Sword), Midnight Plume (Broadblade), Midnight Murmur (Pistols), Midnight Detonation (Gauntlets), Midnight Tempest (Rectifier). The game groups them as "Midnight Hunt", but one run gives one weapon type's set, so each domain is its own source. Membership: `SIERRA_BUFFALO_RESONATORS` and `SIERRA_BUFFALO_WEAPONS` in the same seed files. A new region also needs a value in `ForgeryRegion::REGIONS` and a `*_WEAPON_TYPE_MAPPING_DATA` table in `05_mapping_tables.rb`. |

## Seed pipeline

`db/seeds.rb` wraps everything in one transaction and loads `db/seeds/*.rb` in filename order. Files share objects through the global `$SEED_DATA`.

| File | Creates |
| --- | --- |
| `01_resonators.rb` | Resonators (by rarity/element) with forte stat icons (`stat_a`, `stat_b`) |
| `02_weapons.rb` | Weapons |
| `03_materials.rb` | Materials by type/category; sets `image_url` from the name (`/images/materials/<slug>.png`), `exp_value`, `item_group_id` (rarity-2 name's parameterized form starts a group when `grouped: true`) |
| `04_cost_templates.rb` | Level, ascension, skill, forte node and weapon cost tables |
| `05_mapping_tables.rb` | `ResonatorMaterialMap`, `WeaponMaterialMap`, `WeaponTypeMaterial` (reads `$SEED_DATA`) |
| `06_sources.rb` | Waveplate-costing `Source` rows |
| `07_material_sources.rb` | Material <-> Source links |
| `08_drop_rates.rb` | `DropRate` rows, including the Shell Credit and EXP that boss, weekly and forgery runs also give (header notes the data date; community-spreadsheet derived) |

Seeds must be **idempotent** (`find_or_initialize_by` + `update!`). Production runs `db:seed` on every boot via `bin/docker-entrypoint`. Because it never deletes, removing a row from a seed file does not remove it from production.

## Automated updates

The `game-update` skill (`.claude/skills/game-update/SKILL.md`) finds what a patch added, reports it for approval, then follows the checklists below. Its tools also work on their own:

| Command | Does |
| --- | --- |
| `bin/rails game_data:check` | Compares the local database with live game data and prints a report (also `tmp/game_data/report.md`). Read-only. Exits 1 when they differ. Responses are cached for 12 hours; `FRESH=1` refetches. |
| `bin/rails game_data:download_images` | Fetches image files still missing after the two tasks under [Images](#images) from the game client icons. Never overwrites. `DRY_RUN=1` previews. |

Sources, name aliases and deliberate omissions are in `config/game_data_sources.yml`. The publisher's news feed confirms what is released and lists banners; the encore.moe API (community-run, unofficial) supplies values and icons, with wuwa.wiki's image host as a mirror. Costs are compared as full totals from the app's own planners. EXP and leveling credits, sources and drop rates are not checked.

## Adding a new Resonator (patch checklist)

1. `01_resonators.rb`: add the entry under the right rarity/element (`name`, `weapon_type`, `stat_a`, `stat_b`).
2. Art: see [Images](#images) (portraits, weapon and material icons come from `bin/rails images:download`; skill icons from `bin/rails forte:download_skill_icons`). The seeded `image_url` slug is the lowercased name with `'"#&:` stripped and spaces turned into `-`.
3. `05_mapping_tables.rb`: add the Resonator to `RESONATORS` and its `ResonatorMaterialMap` rows (boss drop, flower, enemy drops, forgery drop, weekly boss).
4. If the Resonator's skill materials use the newer (LF) forgery sets, add its name to `LAHAI_ROI_RESONATORS` (or `SIERRA_BUFFALO_RESONATORS`) in `db/seeds/01_resonators.rb` (the seed stores it as `resonators.region = "lahai_roi"`, default `"base"`; new weapons go in `LAHAI_ROI_WEAPONS` in `db/seeds/02_weapons.rb`); ensure matching `WeaponTypeMaterial` rows exist for that region.
5. If it has a new boss/weekly/forgery material: add it in `03_materials.rb` (+ image in `public/images/materials/`), `07_material_sources.rb`, and `08_drop_rates.rb`.
6. Run `bin/rails db:seed` twice to confirm idempotency, then `bin/rails images:missing` to list the image files still to add (`bin/rails images:download` fetches them locally from the Fandom wiki, deriving each URL from the record name, and converts them to 256x256 PNG; ImageMagick required; add exceptions to `wiki_names` or `overrides` in `config/image_sources.yml`), and `bin/rails test` (`test/models/seed_data_integrity_test.rb` fails if a mapping or source is missing).

## Images

Seeded records point at files under `public/images/` (`resonators/`, `weapons/`, `materials/` as 256x256 PNG; `forte/skills/<slug>/` as 64x64 WebP; `forte/stats/` AVIF). `bin/rails images:missing` lists every absent file (including skill icons). Tools run locally (the wikis are blocked from the cloud sandbox) and need ImageMagick.

**Portraits, weapons, materials: `bin/rails images:download`** (`KIND=resonators|weapons|materials`, `DRY_RUN=1` to preview). Configured in `config/image_sources.yml`; URL resolution order is `overrides` (record name -> full URL), then `fandom`, then `templates`.

- The Fandom wiki stores files at `<base>/<h1>/<h1h2>/<File>/revision/latest`, where `h` is the MD5 of the raw file name. `FandomImageUrl` (`app/services/fandom_image_url.rb`) derives it: file = prefix (`Resonator_`, `Weapon_`, `Item_`) + the name with `:` removed and spaces as `_`, e.g. `Item_Forged_Empyrean's_Sigh.png`. Apostrophes stay literal in the hash.
- All Rovers share one portrait: `wiki_names: { "Rover-Electro": Rover }` maps to `Resonator_Rover.png`.
- A 404 means the wiki file has a different name: add the record to `wiki_names` (file stem) or `overrides` (URL).

**Forte skill icons: `bin/rails forte:download_skill_icons`** fetches from wutheringlab by Resonator name and skill label (`<Name>-<Label>.webp`).

- Newer Resonators (and a few older ones) label the basic attack `Normal-Attack`, Shorekeeper's skill has a trailing hyphen: these are per-slug entries in `config/skill_label_overrides.yml`, the single source read by both `db/seeds/01_resonators.rb` (stored icon paths) and `lib/tasks/forte_icons.rake` (download URL).
- Icons wutheringlab lacks, or serves under a different file name, come from `SKILL_ICON_URL_OVERRIDES` in the rake file (key `"<slug>/<skill_key>"`, any full URL): Hiyuki's Inherent Skill 1 from the Fandom wiki's `Skill_Fine_Snow.png`, and all of Suoming's icons, whose wutheringlab files carry a hash suffix (`Suoming-Resonance-Skill-661cd4cc.webp`) that the default `<Name>-<Label>.webp` URL cannot guess. The icon is still saved under the label name (`normal-attack.webp` when the label override applies).
- After changing label overrides run `bin/rails db:seed` so stored `forte_icons` paths update (production seeds on boot).

## Adding a new weapon

1. Add to `02_weapons.rb` (`name`, `weapon_type`, `rarity`).
2. `05_mapping_tables.rb`: add it to `WEAPONS` and to the `WEAPON_MAPPING_DATA` enemy-drop set it uses (Whisperin, Howler, Ring, Exoswarm Core, Mech Core, Exoswarm Pendant, Autopuppet Kernel, ...). Every weapon needs one; the integrity test fails otherwise.
3. If it uses the newer (LF) forgery set for its weapon type, add its name to `LAHAI_ROI_WEAPONS` (or `SIERRA_BUFFALO_WEAPONS`) in `db/seeds/02_weapons.rb` (stored as `weapons.region = "lahai_roi"`; the planner reads the column).
4. Art: see [Images](#images). New weapon rarities require `WeaponLevelCost`/`WeaponAscensionCost` rows for that `weapon_rarity`.
5. `bin/rails db:seed` twice, `bin/rails images:missing`, `bin/rails test`.

## Adding a new SOL3 phase or updating drop rates

The phase range is one constant, `DropRate::SOL3_PHASES` (`app/models/drop_rate.rb`), used by the `DropRate` and `User` validations, the dashboard dropdown and `Api::V1::ProfileController`. To add phase 9+, change that constant and add seed rows in `08_drop_rates.rb`. Boss, weekly and forgery sources also need their side drops (Shell Credit for all three, Resonator EXP for bosses, Weapon EXP for bosses and weekly challenges) in the same file. All run estimates read rates through `DropRate.averages`, which falls back to the newest phase with data up to the user's phase.

## New or changed sources

Add to `06_sources.rb` (unique `name`; `source_type` one of `forgery_challenge`, `simulation_challenge`, `boss_challenge`, `weekly_challenge`; `waveplate_cost` > 0), link in `07_material_sources.rb`, and add drop rates. `FarmingPriorityService::SOURCE_TYPE_LABELS` supplies display labels; an unknown source type falls back to `humanize`, so add a label there for a new type.
