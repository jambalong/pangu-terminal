require "test_helper"

class GuestDataCleanupJobTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MemoryCacheTestHelper

  setup do
    travel_to GuestDataCleanupJob::STARTS_ON.noon
    GuestDataCleanupJob.checked_on = nil
    Rails.configuration.x.guest_cleanup = true
  end

  teardown do
    travel_back
    Rails.configuration.x.guest_cleanup = nil
    GuestDataCleanupJob.checked_on = nil
  end

  def old_guest_plan(token)
    Plan.create!(guest_token: token, subject: Weapon.first, plan_data: { "input" => {}, "output" => {} })
      .tap { |plan| plan.update_columns(updated_at: 100.days.ago) }
  end

  test "the first page view of a day starts it, once across processes" do
    assert_enqueued_jobs(1, only: GuestDataCleanupJob) { 2.times { get root_path } }

    GuestDataCleanupJob.checked_on = nil # what another process would see
    assert_no_enqueued_jobs(only: GuestDataCleanupJob) { get root_path }

    travel_to 1.day.from_now
    assert_enqueued_jobs(1, only: GuestDataCleanupJob) { get root_path }
  end

  test "waits until visits have been counted for 90 days" do
    travel_to GuestDataCleanupJob::STARTS_ON.yesterday.noon
    assert_no_enqueued_jobs(only: GuestDataCleanupJob) { get root_path }
  end

  test "deletes old guest data" do
    plan = old_guest_plan("gone-guest")
    GuestDataCleanupJob.perform_now
    assert_not Plan.exists?(plan.id)
  end

  test "a guest who comes back that day keeps their data" do
    [ plans_path, root_path, new_user_session_path ].each_with_index do |path, index|
      reset!
      Rails.cache.clear
      GuestDataCleanupJob.checked_on = nil
      plan = old_guest_plan("back-guest-#{index}")
      cookies[:guest_token] = "back-guest-#{index}"
      perform_enqueued_jobs { get path }

      assert Plan.exists?(plan.id), "deleted on a visit to #{path}"
      assert_operator plan.reload.updated_at, :>, 1.minute.ago
    end
  end

  test "a page view does not hand out a guest cookie by itself" do
    get root_path
    assert cookies[:guest_token].blank?
  end

  test "a cache failure does not break the page" do
    cache = Rails.cache
    broken = Object.new
    broken.define_singleton_method(:write) { |*, **| raise "cache down" }
    Rails.cache = broken
    assert_nothing_raised { GuestDataCleanupJob.enqueue_daily }
  ensure
    Rails.cache = cache
  end
end
