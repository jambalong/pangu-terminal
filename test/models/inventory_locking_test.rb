require "test_helper"

# Real transactions on separate connections, so nothing here can run inside one.
class InventoryLockingTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @tokens = []
  end

  teardown do
    InventoryItem.where(guest_token: @tokens).delete_all
  end

  def guest(name)
    token = "lock-#{name}-#{SecureRandom.hex(6)}"
    @tokens << token
    Guest.new(token: token, sol3_phase: "7")
  end

  def in_thread
    Thread.new { ActiveRecord::Base.connection_pool.with_connection { yield } }
  end

  def finish(threads)
    threads.map do |thread|
      assert thread.join(30), "a thread did not finish"
      thread.value
    end
  end

  test "two saves listing the materials in opposite order do not deadlock" do
    owner = guest("order")
    ids = Material.ids

    threads = [ ids, ids.reverse ].map do |order|
      in_thread { 30.times { |round| owner.save_inventory(order.index_with(round)) } }
    end

    assert_nothing_raised { finish(threads) }
    assert_equal ids.size, owner.inventory_items.count
  end

  test "locking keeps existing quantities and creates missing rows at zero" do
    owner = guest("keep")
    kept, missing = Material.order(:id).first(2)
    owner.save_inventory(kept.id => 7)

    locked = InventoryItem.transaction { owner.lock_inventory([ missing.id, kept.id ]) }

    assert_equal({ kept.id => 7, missing.id => 0 }, locked)
    assert_equal [ 7, 0 ], [ kept, missing ].map { |material| owner.inventory_items.find_by!(material: material).quantity }
  end

  test "a row that did not exist is really held" do
    owner = guest("held")
    material = Material.first
    locked = Queue.new

    first = in_thread do
      InventoryItem.transaction do
        owner.lock_inventory([ material.id ])
        locked << true
        sleep 0.3
        owner.save_inventory(material.id => 5)
      end
    end
    second = in_thread do
      locked.pop
      InventoryItem.transaction { owner.lock_inventory([ material.id ]) }
    end

    assert_equal({ material.id => 5 }, finish([ first, second ]).last)
  end

  test "locking the whole inventory takes the rows in material order" do
    owner = guest("whole")
    owner.save_inventory(Material.ids.first(3).index_with(1))
    statements = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |event| statements << event.payload[:sql] }

    InventoryItem.transaction { owner.lock_whole_inventory }

    select = statements.find { |sql| sql.include?("FOR UPDATE") }
    assert_match(/ORDER BY "inventory_items"\."material_id" ASC FOR UPDATE/, select.to_s)
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end
end
