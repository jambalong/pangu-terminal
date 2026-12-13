require "test_helper"

# docs/FEATURE_MAP.md says which test proves which feature. Keep it true:
# every controller is listed with routes, every listed controller still
# exists, and every test path it names exists.
class FeatureMapTest < ActiveSupport::TestCase
  MAP = File.read(Rails.root.join("docs/FEATURE_MAP.md"))
  CONTROLLER_ROOT = Rails.root.join("app/controllers").to_s + "/"

  # Table rows as arrays of cells: Feature, Routes, Controller, Proven by, User-level.
  ROWS = MAP.lines.grep(/\A\|/).map { |line| line.strip.delete_prefix("|").delete_suffix("|").split("|").map(&:strip) }
            .reject { |cells| cells.first == "Feature" || cells.all? { |c| c.match?(/\A-+\z/) } }

  def controller_names
    Dir[CONTROLLER_ROOT + "**/*_controller.rb"].map { |path| path.delete_prefix(CONTROLLER_ROOT).delete_suffix(".rb") }
  end

  test "the table parses into five columns per row" do
    assert ROWS.any?
    bad = ROWS.reject { |cells| cells.size == 5 }
    assert_empty bad, "Malformed feature map rows: #{bad.map(&:first).join(', ')}"
  end

  test "every controller is listed with its routes" do
    missing = controller_names.reject do |name|
      ROWS.any? { |cells| cells[2] == "`#{name}`" && !cells[1].empty? && cells[1] != "-" }
    end
    assert_empty missing, "Add these controllers (with a Routes entry) to docs/FEATURE_MAP.md: #{missing.join(', ')}"
  end

  test "every route path in the feature map matches a real route" do
    patterns = Rails.application.routes.routes.map { |r| r.path.spec.to_s.sub("(.:format)", "") }
    stale = ROWS.flat_map { |cells| cells[1].scan(/`(\/[^`]*)`/).flatten }.reject do |path|
      regex = Regexp.new("\\A" + Regexp.escape(path).gsub("\\*", ".*") + "\\z")
      patterns.any? do |spec|
        spec == path || spec.start_with?(path.delete_suffix("*")) && path.end_with?("*") ||
          spec.gsub(/:[a-z_]+/, ":id") == path.gsub(/:[a-z_]+/, ":id") || regex.match?(spec)
      end
    end
    assert_empty stale, "docs/FEATURE_MAP.md lists routes that do not exist: #{stale.join(', ')}"
  end

  test "every controller named in the feature map still exists" do
    listed = ROWS.map { |cells| cells[2][/`([^`]+)`/, 1] }.compact.uniq
    stale = listed - controller_names
    assert_empty stale, "docs/FEATURE_MAP.md lists controllers that no longer exist: #{stale.join(', ')}"
  end

  test "every test path in the feature map exists" do
    paths = MAP.scan(/`(test\/[^`\s]+)`/).flatten.uniq
    assert paths.any?

    missing = paths.reject { |path| Rails.root.join(path).exist? }
    assert_empty missing, "docs/FEATURE_MAP.md names tests that do not exist: #{missing.join(', ')}"
  end
end
