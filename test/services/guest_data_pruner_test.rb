require "test_helper"

class GuestDataPrunerTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "pruner@example.com", password: "password123")
    @weapon = Weapon.first
    @material = Material.find_by!(name: "Shell Credit")
  end

  def plan_for(age, **owner)
    Plan.create!(subject: @weapon, plan_data: { "input" => {}, "output" => {} }, **owner).tap { |plan| plan.update_columns(updated_at: age.ago) }
  end

  def item_for(age, **owner)
    InventoryItem.create!(material: @material, quantity: 5, **owner).tap { |item| item.update_columns(updated_at: age.ago) }
  end

  test "a dry run counts what it would delete and deletes nothing" do
    plan = plan_for(120.days, guest_token: "old-guest")
    item = item_for(120.days, guest_token: "old-guest")

    assert_equal({ plans: 1, items: 1, deleted: false }, GuestDataPruner.call)
    assert Plan.exists?(plan.id)
    assert InventoryItem.exists?(item.id)
  end

  test "only applying locks the rows, by guest and material" do
    item_for(120.days, guest_token: "old-guest")
    statements = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |event| statements << event.payload[:sql] }

    GuestDataPruner.call
    assert_empty statements.grep(/FOR UPDATE/)

    GuestDataPruner.call(apply: true)
    assert_match(/ORDER BY "inventory_items"\."guest_token" ASC, "inventory_items"\."material_id" ASC FOR UPDATE/,
      statements.grep(/FOR UPDATE/).sole)
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end

  test "applying deletes old guest data and never an account's" do
    old = [ plan_for(120.days, guest_token: "old-guest"), item_for(120.days, guest_token: "old-guest") ]
    kept = [ plan_for(400.days, user: @user), item_for(400.days, user: @user), plan_for(5.days, guest_token: "new-guest") ]

    assert_equal({ plans: 1, items: 1, deleted: true }, GuestDataPruner.call(apply: true))
    assert old.none? { |row| row.class.exists?(row.id) }
    assert kept.all? { |row| row.class.exists?(row.id) }
  end

  test "a guest is kept whole while either their plans or their inventory is in use" do
    plan_for(120.days, guest_token: "uses-items")
    item_for(1.day, guest_token: "uses-items")
    plan_for(1.day, guest_token: "uses-plans")
    item_for(120.days, guest_token: "uses-plans")

    assert_equal({ plans: 0, items: 0, deleted: true }, GuestDataPruner.call(apply: true))
  end

  test "honours a custom age" do
    plan_for(10.days, guest_token: "ten-days")

    assert_equal 0, GuestDataPruner.call(older_than: 30.days)[:plans]
    assert_equal 1, GuestDataPruner.call(older_than: 7.days)[:plans]
  end
end
