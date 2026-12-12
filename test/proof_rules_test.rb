require "test_helper"

# CLAUDE.md carries the proof rules and the log of corrections that became
# checks. Losing either heading silently drops the workflow, so pin them.
class ProofRulesTest < ActiveSupport::TestCase
  CLAUDE_MD = File.read(Rails.root.join("CLAUDE.md"))
  SETTINGS = JSON.parse(File.read(Rails.root.join(".claude/settings.json")))

  test "CLAUDE.md has the Proof rules section with all five rules" do
    section = CLAUDE_MD[/^## Proof rules\n(.*?)(?=^## )/m, 1]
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

  test "the verify skill exists" do
    assert Rails.root.join(".claude/skills/verify/SKILL.md").exist?
  end
end
