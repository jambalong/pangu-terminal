require "test_helper"

# Two real connections each time. One holds a transaction open and only goes on
# once the other is seen waiting for it (or has finished without waiting), so
# nothing depends on lucky timing.
class InventoryConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @token = "race-#{SecureRandom.hex(6)}"
    @guest = Guest.new(token: @token, sol3_phase: "7")
    @shell = Material.find_by!(name: "Shell Credit")
    @drip = Material.find_by!(name: "Inert Metallic Drip")
  end

  teardown do
    InventoryItem.where(guest_token: @token).delete_all
    Plan.where(guest_token: @token).delete_all
    @user&.reload&.destroy!
  end

  def account
    @user = User.create!(email: "#{@token}@example.com", password: "password123", sol3_phase: 7)
  end

  def in_thread
    Thread.new do
      Thread.current.report_on_exception = false
      ActiveRecord::Base.connection_pool.with_connection { yield }
    end
  end

  # Runs `first` in a transaction that stays open until `other` waits for a lock,
  # then runs `rest` in it and commits. Returns what `other` returned or raised.
  def interleave(first:, other:, rest: -> { })
    held = Queue.new
    go = Queue.new
    holder = in_thread do
      ApplicationRecord.transaction do
        first.call
        held << true
        go.pop
        rest.call
      end
    end
    assert held.pop(timeout: 10), "the first transaction did not start"
    waiter = in_thread do
      other.call
    rescue ActiveRecord::ActiveRecordError => e
      e
    end
    wait_until_blocked(waiter)
    go << true

    assert holder.join(10), "the first transaction did not finish"
    holder.value
    assert waiter.join(10), "the second one did not finish"
    waiter.value
  ensure
    # A transaction left open would block the teardown.
    [ holder, waiter ].compact.each { |thread| thread.kill.join if thread.alive? }
  end

  def wait_until_blocked(thread)
    waiting = "SELECT COUNT(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'"
    deadline = 10.seconds.from_now

    # Uncached: tests run with the query cache on.
    while thread.alive? && ActiveRecord::Base.uncached { ActiveRecord::Base.connection.select_value(waiting) }.to_i.zero?
      flunk "the second one neither waited nor finished" if Time.current > deadline
      sleep 0.01
    end
  end

  # Without index scans rows are read in the order they lie in the table.
  def reading_in_table_order
    connection = ActiveRecord::Base.connection
    connection.execute("SET enable_indexscan = off; SET enable_bitmapscan = off")
    yield
  ensure
    connection.execute("RESET enable_indexscan; RESET enable_bitmapscan")
  end

  # Two rows for the guest, lying in the table with the higher material id first,
  # so that only an explicit order locks the lower one first.
  def rows_out_of_order(updated_at: Time.current)
    low, high = Material.order(:id).first(2)
    [ high, low ].each { |material| @guest.save_inventory(material.id => 1) }
    # [ page, line ] on disk.
    row = lambda do |material|
      ActiveRecord::Base.uncached { @guest.inventory_items.where(material: material).pick(Arel.sql("ctid::text")) }.scan(/\d+/).map(&:to_i)
    end
    # Updating a row writes a new copy further on; insert both again until they
    # lie the wrong way round (freed space is sometimes reused).
    20.times do
      break if (row.call(low) <=> row.call(high)).positive?

      @guest.inventory_items.where(material: low).update_all("quantity = quantity")
    end
    assert_equal 1, row.call(low) <=> row.call(high), "could not put the rows out of order"
    @guest.inventory_items.update_all(updated_at: updated_at)
    [ low, high ]
  end

  def quantities(owner) = owner.inventory_items.where("quantity > 0").pluck(:material_id, :quantity).to_h

  test "claiming keeps a row a save adds while the claim runs" do
    user = account
    @guest.save_inventory(@shell.id => 1000)

    result = interleave(
      first: -> { @guest.save_inventory(@drip.id => 6) },
      other: -> { GuestDataClaim.call(user: User.find(user.id), guest: @guest) }
    )

    assert_equal({ inventory: :moved }, result)
    assert_equal({ @shell.id => 1000, @drip.id => 6 }, quantities(user))
    assert_empty @guest.inventory_items
  end

  test "claiming keeps the account's numbers when a run is logged in it meanwhile" do
    user = account
    @guest.save_inventory(@drip.id => 999)
    garden = Source.find_by!(name: "Garden of Salvation").id

    result = interleave(
      first: -> { RunLog.new(user: user, place: garden).then { |log| log.apply!(log.token) } },
      other: -> { GuestDataClaim.call(user: User.find(user.id), guest: @guest) }
    )

    assert_equal({ inventory: :kept_account }, result)
    assert_equal 6, quantities(user)[@drip.id]
  end

  test "a level-up sees rows a save adds while it runs, and leaves none behind" do
    plan = PlanForm.new(subject_type: "Weapon", subject_id: Weapon.find_by!(name: "Kumokiri").id).save(nil, @token).reload
    core = Material.find(plan.plan_data["output"].keys.map(&:to_i).find { |id| id != @shell.id })
    @guest.save_inventory(@shell.id => 5_000_000)
    reached = { "level" => "90", "ascension_rank" => "6" }
    token = PlanLevelUp.new(plan: plan, user: @guest, reached: reached).token

    result = interleave(
      first: -> { @guest.save_inventory(core.id => 500) },
      other: -> { PlanLevelUp.new(plan: Plan.find(plan.id), user: @guest, reached: reached).apply!(token) }
    )

    assert_equal :stale, result
    assert_equal({ @shell.id => 5_000_000, core.id => 500 }, quantities(@guest))
    assert_equal 2, @guest.inventory_items.count
    assert_equal 1, plan.reload.plan_data["input"]["current_level"]
  end

  test "marking a guest as seen does not deadlock with a save" do
    low, high = rows_out_of_order

    result = interleave(
      first: -> { @guest.save_inventory(low.id => 2) },
      other: -> { reading_in_table_order { @guest.touch } },
      rest: -> { @guest.save_inventory(high.id => 2) }
    )

    assert_not_kind_of Exception, result
    assert_equal({ low.id => 2, high.id => 2 }, quantities(@guest))
  end

  test "the cleanup gives way to a save, without deadlocking it" do
    low, high = rows_out_of_order(updated_at: 1.year.ago)

    result = interleave(
      first: -> { @guest.save_inventory(low.id => 2) },
      other: -> { reading_in_table_order { GuestDataPruner.call(apply: true) } },
      rest: -> { @guest.save_inventory(high.id => 2) }
    )

    assert_kind_of ActiveRecord::SerializationFailure, result
    assert_equal({ low.id => 2, high.id => 2 }, quantities(@guest))
  end

  test "a visit during the cleanup keeps the guest's data" do
    @guest.save_inventory(@shell.id => 100)
    @guest.inventory_items.update_all(updated_at: 1.year.ago)

    result = interleave(
      first: -> { @guest.touch },
      other: -> { GuestDataPruner.call(apply: true) }
    )

    assert_kind_of ActiveRecord::SerializationFailure, result
    assert_equal({ @shell.id => 100 }, quantities(@guest))
  end

  test "quick entry sees a number saved while it runs" do
    @guest.save_inventory(@shell.id => 100)

    result = interleave(
      first: -> { @guest.save_inventory(@shell.id => 40) },
      other: -> { InventoryBulkUpdater.call(user: @guest, quantities: { @shell.id => "110" }, shown: { @shell.id => "100" }) }
    )

    assert_equal({ @shell.id => 40 }, result[:conflicts])
    assert_equal({ @shell.id => 40 }, quantities(@guest))
  end
end
