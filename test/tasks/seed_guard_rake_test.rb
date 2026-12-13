require "test_helper"
require "rake"

# db:seed:if_changed falls back to a plain seed when SeedGuard itself raises an
# ActiveRecord error (for example the metadata table is unreachable). With SEED_STRICT=1
# (CI) that error must fail the task instead of being swallowed.
class SeedGuardRakeTest < ActiveSupport::TestCase
  def with_task(outcome: nil)
    original = Rake.application
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    @seeded = false
    Rake::Task.define_task("db:seed") { @seeded = true }
    load Rails.root.join("lib/tasks/seed_guard.rake")
    original_run = SeedGuard.instance_method(:run)
    SeedGuard.send(:define_method, :run) do |**|
      raise ActiveRecord::StatementInvalid, "metadata unreachable" unless outcome
      outcome
    end
    yield Rake::Task["db:seed:if_changed"]
  ensure
    SeedGuard.send(:define_method, :run, original_run) if original_run
    Rake.application = original
  end

  def with_env(values)
    old = values.keys.to_h { |k| [ k, ENV[k] ] }
    values.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    old.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end

  test "without SEED_STRICT a seed error falls back and the task finishes" do
    with_env("SEED_STRICT" => nil, "FORCE_SEED" => "1") do
      with_task do |task|
        _, err = capture_io { task.invoke }
        assert_includes err, "SeedGuard unavailable"
        assert @seeded, "the fallback should still run db:seed"
      end
    end
  end

  test "with SEED_STRICT=1 a seed error fails the task" do
    with_env("SEED_STRICT" => "1", "FORCE_SEED" => "1") do
      with_task do |task|
        capture_io { assert_raises(ActiveRecord::StatementInvalid) { task.invoke } }
      end
    end
  end

  test "reports when the seeds are unchanged" do
    with_task(outcome: :skipped) do |task|
      out, = capture_io { task.invoke }
      assert_includes out, "skipping"
    end
  end

  test "warns when seeding did not complete" do
    with_task(outcome: :incomplete) do |task|
      _, err = capture_io { task.invoke }
      assert_includes err, "did not complete"
    end
  end
end
