require "test_helper"

# A second database connection holds the plan's row while PATCH runs, and commits
# only once PostgreSQL says the request is waiting for it.
class Api::V1::PlanUpdateConcurrencyTest < ActionDispatch::IntegrationTest
  # Both connections must see committed rows, so this test removes its own.
  self.use_transactional_tests = false

  setup do
    @user = User.create!(email: "plan-concurrency@example.com", password: "password123")
    token = @user.api_keys.create!(name: "Writer", can_write: true).raw_token
    @headers = { "Authorization" => "Bearer #{token}" }
    weapon = Weapon.find_by!(name: "Kumokiri")
    @plan = PlanForm.new(subject_type: "Weapon", subject_id: weapon.id, target_level: 40, target_ascension_rank: 2).save(@user, nil)
  end

  teardown { @user&.destroy! }

  test "a change committed while the request runs is kept" do
    patch_while_another_connection do |plan|
      form = PlanForm.from_plan(plan)
      form.current_level = 20
      form.current_ascension_rank = 1
      assert form.save(@user, nil, plan)
    end

    assert_response :ok
    input = @plan.reload.plan_data["input"]
    assert_equal [ 20, 1, 50, 3 ], input.values_at("current_level", "current_ascension_rank", "target_level", "target_ascension_rank")
  end

  test "a plan deleted while the request runs is a 404" do
    patch_while_another_connection(&:destroy!)

    assert_equal [ 404, { "error" => "Record not found" } ], [ response.status, response.parsed_body ]
    assert_not Plan.exists?(@plan.id)
  end

  private

  def patch_while_another_connection
    locked = Queue.new
    other = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        Plan.transaction do
          yield Plan.lock.find(@plan.id)
          locked << true
          wait_until_blocking
        end
      end
    ensure
      locked << false
    end

    if locked.pop
      patch api_v1_plan_path(@plan), params: { target_level: 50, target_ascension_rank: 3 }, headers: @headers, as: :json
    end
    assert other.value, "the request never waited for the other connection"
  ensure
    other&.join
  end

  def wait_until_blocking
    sql = "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE pg_backend_pid() = ANY(pg_blocking_pids(pid)))"
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    until Plan.uncached { Plan.connection.select_value(sql) }
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      Plan.connection.execute("SELECT pg_stat_clear_snapshot()")
      sleep 0.01
    end
    true
  end
end
