# Development Setup

## Prerequisites

- Ruby 3.4.7 (`.ruby-version`; `mise.toml` pins it for mise users). [rv](https://github.com/spinel-coop/rv) also works (see [Windows / WSL2](#windows--wsl2))
- Docker + Docker Compose (PostgreSQL 17 for dev/test), or a native PostgreSQL 16+
- A C compiler and headers for gems with native extensions (`build-essential`, `pkg-config`, `libssl-dev`, `libpq-dev`, `libyaml-dev`, `zlib1g-dev`, `libffi-dev` on Debian/Ubuntu). Precompiled rubies do not remove this: the gems still compile
- Optional: ImageMagick (`magick`/`convert`) for the `forte:*` and `images:*` rake tasks; Chromium for system tests

## First run

```bash
git clone https://github.com/jambalong/pangu-terminal.git && cd pangu-terminal
bundle install
cp .env.example .env          # POSTGRES_USER / POSTGRES_PASSWORD (both default to pangu_terminal)
docker-compose up -d          # Postgres 17 on 127.0.0.1:5432, volume `pangu-terminal-pgdata`
bin/rails db:prepare          # creates pangu_terminal_development / _test, migrates, seeds
bin/dev                       # http://localhost:3000
```

`bin/setup` does the gem + database steps and then starts `bin/dev` (`--skip-server`, `--reset` supported).

**Password-authentication errors**: the Docker volume keeps the credentials from its first run. Recreate with `docker-compose down -v && docker-compose up -d`.

`.env` is loaded by `dotenv-rails` and gitignored. `config/database.yml` connects to `127.0.0.1:5432` using those variables for development and test; production uses `DATABASE_URL`.

## Local sign-in

Accounts come only from OAuth (Google, Discord, GitHub), so with no provider variables set `/sign-in` says sign-in is unavailable. Guests can still use the planner at `/app/planner`. To sign in locally, register a free OAuth app with one provider and put its credentials in `.env`. GitHub is the quickest: Settings, Developer settings, OAuth Apps, New OAuth App, homepage `http://localhost:3000`, callback URL `http://localhost:3000/users/auth/github/callback`, then set:

```bash
GITHUB_CLIENT_ID=...
GITHUB_CLIENT_SECRET=...
```

Restart `bin/dev`. Google (`/users/auth/google_oauth2/callback`) and Discord (`/users/auth/discord/callback`) work the same way with `GOOGLE_CLIENT_ID/SECRET` and `DISCORD_CLIENT_ID/SECRET`. The first sign-in creates an account with a random username (`rover-1234`); guest plans move to it. Tests never need real providers: they use OmniAuth test mode (see [TESTING.md](TESTING.md)).

## Windows / WSL2

Developed and tested on WSL2 (Ubuntu or another distro) with zsh/bash.

- Keep the repo in the Linux filesystem (`~/Dev/...`), not under `/mnt/c`: Bundler and file watching are very slow there.
- **Ruby with rv:** `curl -LsSf https://rv.dev/install | sh`, then `source $HOME/.cargo/env`. In the repo, `rv clean-install` installs the Ruby from `.ruby-version` plus the gems. Run `rv shell zsh` (or `bash`) and add what it prints to `~/.zshrc`; after that plain `bin/dev` and `bin/rails ...` use the project Ruby. Without the shell integration, use `rv run bin/rails ...` for Ruby scripts only: `bin/dev` is a `sh` script and fails with "no Ruby script found".
- **Build tools first:** `rv clean-install` fails with "You have to install development tools first" on every native gem until the compiler and headers above are installed.
- **Docker Desktop:** enable WSL integration for your distro (Settings, Resources, WSL Integration). Do not also install Docker Engine inside the distro: two daemons fight over `/var/run/docker.sock`. If `docker compose up -d` says "permission denied while trying to connect to the docker API", add yourself to the group and restart the shell: `sudo usermod -aG docker $USER` (run `wsl --shutdown` from PowerShell if it persists).
- **Git credentials:** if `git push` prints "git-credential-manager.exe: not found", point git at the real helper: `git config --global credential.helper "/mnt/c/Program\ Files/Git/mingw64/bin/git-credential-manager.exe"` (check the path with `ls "/mnt/c/Program Files/Git/"*/bin/git-credential-manager*.exe`), or use `gh auth login && gh auth setup-git`.

## Images

New game data needs image files (see [GAME_DATA.md](GAME_DATA.md#images)): `bin/rails images:missing` lists what is absent, `DRY_RUN=1 bin/rails images:download` previews the URLs, `bin/rails images:download` fetches portraits, weapon icons and material icons, and `bin/rails forte:download_skill_icons` fetches the forte skill icons. Commit the files on a branch and open a PR.

## Processes

`bin/dev` runs `bin/rails server` on `PORT` (default 3000); there is no `Procfile.dev`. There is no CSS build step; Propshaft serves `app/assets/stylesheets/` directly. Jobs run in-process in development (the `:async` adapter), so no queue worker is needed locally.

## Credentials and the Farming Advisor

The advisor reads `Rails.application.credentials.gemini_api_key` (`config/initializers/ruby_llm.rb`; model `gemini-3.1-flash-lite`, 30 s request timeout, 20 s `LlmClient` timeout). Credentials are encrypted in `config/credentials.yml.enc`; the key is `config/master.key` (gitignored, not in the repo). Without the key the app runs and the advisor shows a static fallback message. To use your own key: `bin/rails credentials:edit` (this replaces the repo's encrypted file and master key for your checkout; do not commit that change).

## Handy tasks

```bash
bin/rails db:seed                       # re-run game-data seeds (idempotent)
bin/rails db:seed:replant               # wipe + reseed (dev/test only)
bin/rails forte:download_stat_icons     # fetch forte stat icons into public/images/forte/stats
bin/rails forte:download_skill_icons    # fetch per-Resonator skill icons into public/images/forte/skills
bin/rails images:missing                # list seeded records whose image files are missing
bin/rails images:download               # fetch missing portraits/weapons/materials from the Fandom wiki (KIND=..., DRY_RUN=1 to preview URLs)
bin/rails console
bin/rails routes
```

## Editor/tooling

`.rubocop.yml` inherits rubocop-rails-omakase; `ruby-lsp` is in the development group; `.herb.yml` configures the Herb ERB linter/formatter.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `PG::ConnectionBad` / connection refused | `docker-compose up -d`; check port 5432 is free |
| `password authentication failed` | Recreate the volume (above) or make `.env` match the existing volume |
| CSS change not showing | No build step exists. Hard refresh; in test/production-like runs restart the server because Propshaft caches asset digests at boot |
| `ActiveSupport::MessageEncryptor::InvalidMessage` | No/incorrect `config/master.key`; only needed for credentials (advisor key, production) |
| `You have to install development tools first` while installing gems | Install the compiler and headers listed under Prerequisites, then rerun `rv clean-install` / `bundle install` |
| `permission denied ... /var/run/docker.sock` | Add your user to the `docker` group and restart the shell; check Docker Desktop's WSL integration |
| `rv run bin/dev`: `no Ruby script found in input` | `bin/dev` is a shell script: set up `rv shell` integration and run `bin/dev` directly |
| `git-credential-manager.exe: not found` on push | Fix `credential.helper` (see Windows / WSL2) |

## Cloud sandboxes (no Docker)

See "Cloud/sandbox sessions without Docker" in [AGENTS.md](../AGENTS.md) for running the test suite against the system Postgres when Docker and Ruby 3.4.7 are unavailable.

## Claude Code local settings

`.claude/settings.json` is tracked and holds the shared allow/deny rules. The one-way-door rules from the proof rules in `CLAUDE.md` (push, PRs and PR comments, releases, issues, migrations, seeds, deletes, outbound POSTs, outbound mail) live in `.claude/settings.local.json`, which is gitignored and personal, so it is never in a fresh checkout.

`bin/setup` creates it from the tracked `.claude/settings.local.json.example` when it is missing, and never overwrites an existing file. If you already have one, merge the `ask` entries below into it by hand. These rules are deliberately broad, so some routine commands (`bin/rails db:prepare`, `db:seed`, `rm -f`, `gh issue view`) prompt too; that is expected, and the prompt is the point for the destructive spellings. Read it before approving. The example, which this block must match exactly:

```json
{
  "permissions": {
    "ask": [
      "Bash(git push:*)",
      "Bash(git branch -D:*)",
      "Bash(git branch -d:*)",
      "Bash(git branch --delete:*)",
      "Bash(git reset --hard:*)",
      "Bash(git clean:*)",
      "Bash(gh pr create:*)",
      "Bash(gh pr merge:*)",
      "Bash(gh pr close:*)",
      "Bash(gh pr comment:*)",
      "Bash(gh pr review:*)",
      "Bash(gh pr edit:*)",
      "Bash(gh pr ready:*)",
      "Bash(gh issue:*)",
      "Bash(gh release:*)",
      "Bash(gh api:*)",
      "Bash(gh repo:*)",
      "Bash(bin/rails db:migrate:*)",
      "Bash(bin/rails db:seed:*)",
      "Bash(bin/rails db:setup:*)",
      "Bash(bin/rails db:schema:load:*)",
      "Bash(bin/rails db:truncate_all:*)",
      "Bash(bin/rails db:migrate:reset:*)",
      "Bash(bin/rails db:environment:set:*)",
      "Bash(bin/rails db:prepare:*)",
      "Bash(bin/rails db:rollback:*)",
      "Bash(bin/rails plans:recompute:*)",
      "Bash(APPLY=1 bin/rails plans:recompute:*)",
      "Bash(rm -rf:*)",
      "Bash(rm -fr:*)",
      "Bash(rm -r:*)",
      "Bash(rm -f:*)",
      "Bash(curl -X POST:*)",
      "Bash(curl -d:*)",
      "Bash(curl --data:*)",
      "Bash(curl --request POST:*)",
      "Bash(curl -X PUT:*)",
      "Bash(curl -X PATCH:*)",
      "Bash(curl -X DELETE:*)",
      "Bash(curl --data-raw:*)",
      "Bash(curl --data-binary:*)",
      "Bash(curl --form:*)",
      "Bash(curl -F:*)",
      "Bash(curl -T:*)",
      "Bash(curl --upload-file:*)",
      "Bash(wget --post-data:*)",
      "Bash(wget --post-file:*)",
      "Bash(wget --method:*)",
      "Bash(sudo:*)",
      "Bash(render:*)",
      "Bash(*=* bin/rails db:migrate:*)",
      "Bash(*=* bin/rails db:seed:*)",
      "Bash(*=* bin/rails db:prepare:*)",
      "Bash(*=* bin/rails db:rollback:*)",
      "Bash(*=* bin/rails db:setup:*)",
      "Bash(*=* bin/rails db:schema:load:*)",
      "Bash(*=* bin/rails db:truncate_all:*)",
      "Bash(*=* bin/rails plans:recompute:*)",
      "Bash(*=* git push:*)",
      "Bash(bundle exec rails db:migrate:*)",
      "Bash(bundle exec rails db:seed:*)",
      "Bash(bundle exec rails db:setup:*)",
      "Bash(bundle exec rails db:schema:load:*)",
      "Bash(bundle exec rails db:truncate_all:*)",
      "Bash(bundle exec rails db:rollback:*)",
      "Bash(bundle exec rails plans:recompute:*)",
      "Bash(bundle exec rake db:migrate:*)",
      "Bash(bundle exec rake db:seed:*)",
      "Bash(bundle exec rake db:setup:*)",
      "Bash(bundle exec rake db:schema:load:*)",
      "Bash(bundle exec rake db:truncate_all:*)",
      "Bash(bundle exec rake db:rollback:*)",
      "Bash(bundle exec rake plans:recompute:*)",
      "Bash(bin/rake db:migrate:*)",
      "Bash(bin/rake db:seed:*)",
      "Bash(bin/rake db:setup:*)",
      "Bash(bin/rake db:schema:load:*)",
      "Bash(bin/rake db:truncate_all:*)",
      "Bash(bin/rake db:rollback:*)",
      "Bash(bin/rake plans:recompute:*)",
      "Bash(rails db:migrate:*)",
      "Bash(rails db:seed:*)",
      "Bash(rails db:setup:*)",
      "Bash(rails db:schema:load:*)",
      "Bash(rails db:truncate_all:*)",
      "Bash(rails db:rollback:*)",
      "Bash(rails plans:recompute:*)",
      "Bash(rake db:migrate:*)",
      "Bash(rake db:seed:*)",
      "Bash(rake db:setup:*)",
      "Bash(rake db:schema:load:*)",
      "Bash(rake db:truncate_all:*)",
      "Bash(rake db:rollback:*)",
      "Bash(rake plans:recompute:*)",
      "Bash(git -C * push:*)",
      "Bash(git -c * push:*)",
      "mcp__claude_ai_Gmail__send_message",
      "mcp__claude_ai_Gmail__reply",
      "mcp__claude_ai_Gmail__forward"
    ]
  }
}
```

`test/proof_rules_test.rb` checks that this block equals the example and covers every one-way door in `CLAUDE.md` Rule 4. It cannot check your own local copy, so compare yours with the example after a fresh clone.
