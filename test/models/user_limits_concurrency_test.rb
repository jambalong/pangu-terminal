require "test_helper"

# Real connections: every thread starts at once, and the user's row lock must let
# only one of them through at a time.
class UserLimitsConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @user = User.new(display_name: "racer")
    @user.identities.build(provider: "discord", uid: "race-#{SecureRandom.hex(4)}")
    @user.identities.build(provider: "github", uid: "race-#{SecureRandom.hex(4)}")
    @user.save!
  end

  teardown { @user.reload.destroy! }

  # Holds the user's row until every thread is waiting or done, so none can finish early.
  def at_once(*jobs)
    threads = nil
    @user.class.transaction do
      @user.lock!
      threads = jobs.map { |job| Thread.new { ActiveRecord::Base.connection_pool.with_connection { job.call(User.find(@user.id)) } } }
      sleep 0.3
    end
    threads.map(&:value)
  end

  test "two unlinks at once leave one provider" do
    results = at_once(*@user.identities.ids.map { |id| ->(user) { user.unlink(user.identities.find(id)) } })

    assert_equal [ false, true ], results.sort_by(&:to_s)
    assert_equal 1, @user.identities.reload.size
  end

  test "keys created at once stay within the limit" do
    2.times { |n| @user.api_keys.create!(name: "k#{n}") }
    at_once(*Array.new(3) { ->(user) { user.api_keys.create(name: "k") } })

    assert_equal 3, @user.api_keys.count
  end
end
