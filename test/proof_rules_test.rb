require "test_helper"

# CLAUDE.md carries the proof rules and the log of corrections that became
# checks. Losing either heading silently drops the workflow, so pin them.
class ProofRulesTest < ActiveSupport::TestCase
  CLAUDE_MD = File.read(Rails.root.join("CLAUDE.md"))
  # One entry per one-way door named in CLAUDE.md Rule 4.
  REQUIRED_ASK_RULES = [
    "Bash(git push:*)", "Bash(git branch -D:*)", "Bash(gh pr create:*)", "Bash(gh pr merge:*)",
    "Bash(gh pr comment:*)", "Bash(gh pr review:*)", "Bash(gh issue:*)", "Bash(gh release:*)",
    "Bash(bin/rails db:migrate:*)", "Bash(bin/rails db:seed:*)", "Bash(rm -rf:*)",
    "Bash(curl -X POST:*)", "mcp__claude_ai_Gmail__send_message",
    "Bash(git branch -d:*)", "Bash(bin/rails db:setup:*)", "Bash(bin/rails db:schema:load:*)",
    "Bash(bin/rails db:truncate_all:*)", "Bash(rm -r:*)", "Bash(rm -fr:*)",
    "Bash(curl --request POST:*)", "Bash(curl -X PUT:*)", "Bash(curl -X DELETE:*)", "Bash(wget --post-data:*)",
    "Bash(*=* bin/rails db:migrate:*)", "Bash(*=* bin/rails db:seed:*)", "Bash(*=* bin/rails plans:recompute:*)",
    "Bash(*=* git push:*)", "Bash(bundle exec rails db:migrate:*)", "Bash(bin/rake db:seed:*)",
    "Bash(rails db:schema:load:*)", "Bash(git -C * push:*)", "Bash(git -c * push:*)",
    "Bash(git reset --hard:*)", "Bash(gh pr edit:*)", "Bash(bin/rails db:rollback:*)"
  ].freeze
  SETTINGS = JSON.parse(File.read(Rails.root.join(".claude/settings.json")))

  test "CLAUDE.md has the Proof rules section with all five rules" do
    section = CLAUDE_MD[/^## Proof rules\n(.*?)(?=^## |\z)/m, 1]
    assert section, "CLAUDE.md lost its '## Proof rules' heading"
    assert_equal 5, section.scan(/^\d+\. \*\*/).size
  end

  test "CLAUDE.md has an Applied learnings section" do
    assert_match(/^## Applied learnings$/, CLAUDE_MD)
  end

  test "commits and PRs carry no AI attribution" do
    assert_equal "", SETTINGS.dig("attribution", "commit")
    assert_equal "", SETTINGS.dig("attribution", "pr")
  end

  test "the one-way-door ask rules are documented and shipped as an example" do
    doc = File.read(Rails.root.join("docs/DEVELOPMENT.md"))
    block = doc[/^## Claude Code local settings\n.*?```json\n(.*?)```/m, 1]
    assert block, "docs/DEVELOPMENT.md lost its 'Claude Code local settings' JSON block"

    example = File.read(Rails.root.join(".claude/settings.local.json.example"))
    assert_equal JSON.parse(example), JSON.parse(block), "docs block and .claude/settings.local.json.example differ"

    ask = JSON.parse(example).dig("permissions", "ask")
    assert_empty REQUIRED_ASK_RULES - ask, "ask rules are missing: #{(REQUIRED_ASK_RULES - ask).join(', ')}"
    assert_includes CLAUDE_MD, "docs/DEVELOPMENT.md#claude-code-local-settings"
  end

  test "bin/setup creates the local settings from the example without overwriting" do
    setup = File.read(Rails.root.join("bin/setup"))
    assert_includes setup, ".claude/settings.local.json.example"
    assert_match(/unless File\.exist\?\("\.claude\/settings\.local\.json"\)/, setup)
  end

  test "the verify skill exists" do
    assert Rails.root.join(".claude/skills/verify/SKILL.md").exist?
  end
end
