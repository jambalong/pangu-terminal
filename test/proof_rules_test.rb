require "test_helper"

# CLAUDE.md carries the proof rules and the log of corrections that became
# checks. Losing either heading silently drops the workflow, so pin them.
class ProofRulesTest < ActiveSupport::TestCase
  CLAUDE_MD = File.read(Rails.root.join("CLAUDE.md"))
  # The full ask list, one entry per line. Adding or removing a one-way-door rule means
  # editing this list, the example file and docs/DEVELOPMENT.md together.
  EXPECTED_ASK_RULES = [
    "Bash(*git*push*)",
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
    "Bash(*db:migrate*)",
    "Bash(*db:seed*)",
    "Bash(*db:setup*)",
    "Bash(*db:schema:load*)",
    "Bash(*db:truncate_all*)",
    "Bash(*db:rollback*)",
    "Bash(*db:prepare*)",
    "Bash(*db:drop*)",
    "Bash(*db:reset*)",
    "Bash(*db:environment:set*)",
    "Bash(*plans:recompute*)",
    "Bash(rm -rf:*)",
    "Bash(rm -fr:*)",
    "Bash(rm -r:*)",
    "Bash(rm -f:*)",
    "Bash(*curl* -X*)",
    "Bash(*curl* -d*)",
    "Bash(*curl* --data*)",
    "Bash(*curl* --json*)",
    "Bash(*curl* --request*)",
    "Bash(*curl* -F*)",
    "Bash(*curl* --form*)",
    "Bash(*curl* -T*)",
    "Bash(*curl* --upload-file*)",
    "Bash(*wget*--post*)",
    "Bash(*wget*--method*)",
    "Bash(sudo:*)",
    "Bash(render:*)",
    "mcp__claude_ai_Gmail__send_message",
    "mcp__claude_ai_Gmail__reply",
    "mcp__claude_ai_Gmail__forward"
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
    assert_empty EXPECTED_ASK_RULES - ask, "ask rules are missing: #{(EXPECTED_ASK_RULES - ask).join(', ')}"
    assert_empty ask - EXPECTED_ASK_RULES, "ask rules not in EXPECTED_ASK_RULES: #{(ask - EXPECTED_ASK_RULES).join(', ')}"
    assert_includes CLAUDE_MD, "docs/DEVELOPMENT.md#claude-code-local-settings"
  end

  test "bin/setup creates the local settings from the example without overwriting" do
    setup = File.read(Rails.root.join("bin/setup"))
    assert_includes setup, ".claude/settings.local.json.example"
    assert_match(/unless File\.exist\?\("\.claude\/settings\.local\.json"\)/, setup)
  end

  test "destructive database tasks are denied in every spelling" do
    deny = SETTINGS.dig("permissions", "deny")
    [ "Bash(*db:drop*)", "Bash(*db:reset*)", "Bash(*db:seed:replant*)", "Bash(*db:migrate:reset*)" ].each do |rule|
      assert_includes deny, rule
    end
  end

  test "the verify skill exists" do
    assert Rails.root.join(".claude/skills/verify/SKILL.md").exist?
  end
end
