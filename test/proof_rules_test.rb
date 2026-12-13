require "test_helper"

# CLAUDE.md carries the proof rules and the log of corrections that became
# checks. Losing either heading silently drops the workflow, so pin them.
class ProofRulesTest < ActiveSupport::TestCase
  CLAUDE_MD = File.read(Rails.root.join("CLAUDE.md"))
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

  test "the one-way-door ask rules are documented, since the local file is not tracked" do
    doc = File.read(Rails.root.join("docs/DEVELOPMENT.md"))
    block = doc[/^## Claude Code local settings\n.*?```json\n(.*?)```/m, 1]
    assert block, "docs/DEVELOPMENT.md lost its 'Claude Code local settings' JSON block"

    ask = JSON.parse(block).dig("permissions", "ask")
    required = [ "Bash(git push:*)", "Bash(gh pr create:*)", "Bash(gh pr merge:*)",
                 "Bash(gh release:*)", "Bash(bin/rails db:migrate:*)", "Bash(bin/rails db:seed:*)",
                 "Bash(git branch -D:*)", "Bash(rm -rf:*)" ]
    assert_empty required - ask, "documented ask rules are missing: #{(required - ask).join(', ')}"
    assert_includes CLAUDE_MD, "docs/DEVELOPMENT.md#claude-code-local-settings"
  end

  test "the verify skill exists" do
    assert Rails.root.join(".claude/skills/verify/SKILL.md").exist?
  end
end
