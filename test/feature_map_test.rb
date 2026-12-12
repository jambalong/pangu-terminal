require "test_helper"

# docs/FEATURE_MAP.md says which test proves which feature. Keep it true:
# every controller is listed, and every test path it names exists.
class FeatureMapTest < ActiveSupport::TestCase
  MAP = File.read(Rails.root.join("docs/FEATURE_MAP.md"))

  test "every controller appears in the feature map" do
    names = Dir[Rails.root.join("app/controllers/**/*_controller.rb")].map do |path|
      path.delete_prefix(Rails.root.join("app/controllers/").to_s).delete_suffix(".rb")
    end

    missing = names.reject { |name| MAP.include?("`#{name}`") }
    assert_empty missing, "Add these controllers to docs/FEATURE_MAP.md: #{missing.join(', ')}"
  end

  test "every test path in the feature map exists" do
    paths = MAP.scan(/`(test\/[^`\s]+)`/).flatten.uniq
    assert paths.any?

    missing = paths.reject { |path| Rails.root.join(path).exist? }
    assert_empty missing, "docs/FEATURE_MAP.md names tests that do not exist: #{missing.join(', ')}"
  end
end
