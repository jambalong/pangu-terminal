require "test_helper"

class FarmingDataTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "farming_data@example.com", password: "password123", sol3_phase: 7)
    @shell = Material.find_by!(name: "Shell Credit")
    @source = Source.find_by!(name: "Midnight Plume")
  end

  def rates(phase, type = "forgery_drop") = FarmingData.new(sol3_phase: phase).rates(@source, type)

  def seeded(phase)
    DropRate.where(source: @source, material_type: "forgery_drop", sol3_phase: phase).pluck(:rarity, :avg_quantity).to_h
  end

  test "rates come from the newest phase with data up to the player's" do
    DropRate.where(source: @source, material_type: "forgery_drop", sol3_phase: 8).delete_all

    assert_equal seeded(7), rates(8)
    DropRate.create!(source: @source, material_type: "forgery_drop", sol3_phase: 8, rarity: 2, avg_quantity: 99)
    assert_equal seeded(7), rates(7)
    assert_equal({ 2 => 99 }, rates(8))
    assert_equal seeded(6), rates(6)
  end

  test "an unknown type or a phase below the data gives no rates" do
    assert_equal({}, rates(7, "nothing_drops_this"))
    assert_equal({}, rates(1))
  end

  test "owned is empty without an inventory" do
    InventoryItem.create!(user: @user, material: @shell, quantity: 5)

    assert_equal({}, FarmingData.new(sol3_phase: 7).owned)
  end

  test "owned holds only the player's own quantities" do
    core = Material.find_by!(name: "Basic Energy Core")
    guest = Guest.new(token: "farming-data-guest", sol3_phase: 7)
    other = Guest.new(token: "farming-data-other", sol3_phase: 7)
    InventoryItem.create!(user: @user, material: @shell, quantity: 5)
    InventoryItem.create!(**guest.inventory_key, material: core, quantity: 7)
    InventoryItem.create!(**other.inventory_key, material: @shell, quantity: 9)

    assert_equal({ @shell.id => 5 }, FarmingData.new(sol3_phase: 7, inventory: @user.inventory_items).owned)
    assert_equal({ core.id => 7 }, FarmingData.new(sol3_phase: 7, inventory: guest.inventory_items).owned)
  end

  test "sharing the data gives the optimizer the same answer" do
    plans = shared_plans
    InventoryItem.create!(user: @user, material: @shell, quantity: 50_000)
    data = FarmingData.new(sol3_phase: 7, inventory: @user.inventory_items)

    alone = OptimizerService.call(user: @user, plans: plans)
    shared = OptimizerService.call(user: @user, plans: plans, data: data)

    assert_operator alone[:totals][:total_runs], :>, 0
    assert_equal alone.values_at(:totals, :weekly_runs, :locked_count), shared.values_at(:totals, :weekly_runs, :locked_count)
    assert_equal alone[:results].transform_values { |row| row[:deficit] }, shared[:results].transform_values { |row| row[:deficit] }
  end

  test "a second run on the same data needs no queries" do
    plans = shared_plans
    data = FarmingData.new(sol3_phase: 7, inventory: @user.inventory_items)
    OptimizerService.call(user: @user, plans: plans, data: data)

    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      OptimizerService.call(user: @user, plans: plans, data: data)
    end

    assert_equal 0, count
  end

  private

  # A Resonator and a Weapon plan, with subjects loaded as the controller does.
  def shared_plans
    PlanForm.new(subject_type: "Resonator", subject_id: Resonator.find_by!(name: "Aalto").id).save(@user, nil)
    PlanForm.new(subject_type: "Weapon", subject_id: Weapon.find_by!(name: "Kumokiri").id).save(@user, nil)
    @user.plans.preload(:subject).by_priority.to_a
  end
end
