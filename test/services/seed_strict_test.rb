require "test_helper"

# db/seeds.rb swallows seed errors so a bad seed never blocks a production boot,
# which also made `db:seed:replant` exit 0 on a broken seed. SEED_STRICT=1 (CI and
# bin/ci) makes it re-raise. These tests load the real seeds.rb with one failing seed file.
class SeedStrictTest < ActiveSupport::TestCase
  SEEDS = Rails.root.join("db/seeds.rb")

  def with_failing_seed
    original = Dir.method(:[])
    previous_data = $SEED_DATA
    broken = Tempfile.new([ "broken_seed", ".rb" ])
    broken.write("raise 'deliberately broken seed'\n")
    broken.flush
    Dir.define_singleton_method(:[]) { |*args| args.first.to_s.end_with?("db/seeds/*.rb") ? [ broken.path ] : original.call(*args) }
    yield
  ensure
    Dir.define_singleton_method(:[], original) if original
    $SEED_DATA = previous_data
    broken&.close!
  end

  def with_env(value)
    old = ENV["SEED_STRICT"]
    value.nil? ? ENV.delete("SEED_STRICT") : ENV["SEED_STRICT"] = value
    yield
  ensure
    old.nil? ? ENV.delete("SEED_STRICT") : ENV["SEED_STRICT"] = old
  end

  test "without SEED_STRICT a failing seed is swallowed and flagged incomplete" do
    with_env(nil) do
      with_failing_seed { capture_io { load SEEDS } }
    end
    assert_equal false, $SEED_COMPLETED
  end

  test "SEED_STRICT values other than 1 stay non-strict" do
    [ "0", "false", "" ].each do |value|
      with_env(value) do
        with_failing_seed { capture_io { load SEEDS } }
      end
      assert_equal false, $SEED_COMPLETED, "SEED_STRICT=#{value.inspect} should not raise"
    end
  end

  test "with SEED_STRICT a failing seed raises so the process exits non-zero" do
    error = nil
    with_env("1") do
      with_failing_seed do
        capture_io do
          error = assert_raises(RuntimeError) { load SEEDS }
        end
      end
    end
    assert_equal "deliberately broken seed", error.message
    assert_equal false, $SEED_COMPLETED
  end
end
