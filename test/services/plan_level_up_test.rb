require "test_helper"

class PlanLevelUpTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "levelup@example.com", password: "password123")
    @credit = Material.find_by!(name: "Shell Credit")
  end

  def plan_for(subject, **attributes)
    PlanForm.new(subject_type: subject.class.name, subject_id: subject.id, **attributes).save(@user, nil).reload
  end

  def stock(quantity)
    InventoryItem.insert_all(Material.ids.map { |id| { user_id: @user.id, material_id: id, quantity: quantity } })
  end

  def level_up(plan, reached, user: @user)
    PlanLevelUp.new(plan: plan, user: user, reached: reached)
  end

  test "moves the plan forward and spends exactly the planner's cost for the step" do
    resonator = Resonator.find_by!(name: "Aalto")
    plan = plan_for(resonator)
    stock(5_000_000)
    reached = { "level" => "40", "ascension_rank" => "1", "basic_attack" => "3", "forte_circuit_node_1" => "1" }

    expected = PlanForm.new(subject_type: "Resonator", subject_id: resonator.id, target_level: 40, target_ascension_rank: 1,
      basic_attack_target: 3, resonance_skill_target: 1, forte_circuit_target: 1, resonance_liberation_target: 1, intro_skill_target: 1,
      **PlanLevelUp::NODES.to_h { |node| [ node.to_sym, node == "forte_circuit_node_1" ? 1 : 0 ] }).plan_data[:output]

    subject = level_up(plan, reached)
    assert subject.valid?
    assert_equal :leveled_up, subject.apply!(subject.token)

    input = plan.reload.plan_data["input"]
    assert_equal [ 40, 90, 1, 6 ], input.values_at("current_level", "target_level", "current_ascension_rank", "target_ascension_rank")
    assert_equal 3, input["current_skill_levels"]["basic_attack"]
    assert_equal 10, input["target_skill_levels"]["basic_attack"]
    assert_equal 0, input["forte_node_upgrades"]["forte_circuit_node_1"]
    assert_equal 1, input["forte_node_upgrades"]["forte_circuit_node_2"]

    quantities = @user.inventory_items.pluck(:material_id, :quantity).to_h
    assert_equal expected.to_h, quantities.transform_values { |quantity| 5_000_000 - quantity }.reject { |_, used| used.zero? }
  end

  test "the step and what is left add up to the original plan" do
    plan = plan_for(Resonator.find_by!(name: "Aalto"))
    before = plan.reload.plan_data["output"].transform_keys(&:to_i)
    subject = level_up(plan, { "level" => "60", "ascension_rank" => "3", "intro_skill" => "6" })
    used = subject.lines.to_h { |line| [ line.material.id, line.needed ] }
    subject.apply!(subject.token)
    after = plan.reload.plan_data["output"].transform_keys(&:to_i)

    before.each do |id, quantity|
      # EXP is rounded up to whole items for each half, so the halves can need one more.
      extra = Material.find(id).material_type.in?(InventoryDeduction::EXP_TYPES) ? [ 0, 1 ] : [ 0 ]
      assert_includes extra, used.fetch(id, 0) + after.fetch(id, 0) - quantity, Material.find(id).name
    end
  end

  test "levelling in parts costs the shown EXP and leaves the rest rounded up" do
    plan = plan_for(Resonator.find_by!(name: "Aalto"), target_level: 40, target_ascension_rank: 1)
    potion = Material.find_by!(name: "Basic Resonance Potion")
    stock(5_000_000)
    exp = ->(levels) { ResonatorLevelCost.where(level: levels).sum(:exp_required) }
    subject = level_up(plan, { "level" => "20" })

    assert_equal exp.(2..20).fdiv(1000).ceil, subject.lines.find { |line| line.material == potion }.needed
    assert_equal :leveled_up, subject.apply!(subject.token)
    assert_equal exp.(21..40).fdiv(1000).ceil, plan.reload.plan_data["output"][potion.id.to_s]
    assert_equal 5_000_000 - 34, @user.inventory_items.find_by!(material: potion).quantity
  end

  test "finishing a weapon plan removes it" do
    plan = plan_for(Weapon.find_by!(name: "Kumokiri"))
    subject = level_up(plan, level_up(plan, {}).all_targets)

    assert subject.valid?
    assert subject.finished?
    assert_equal :finished, subject.apply!(subject.token)
    assert_not Plan.exists?(plan.id)
  end

  test "never blocks when the inventory is too low" do
    plan = plan_for(Weapon.find_by!(name: "Kumokiri"))
    @user.inventory_item_for(@credit).update!(quantity: 5)
    subject = level_up(plan, { "level" => "20" })

    assert subject.short?
    assert_equal :leveled_up, subject.apply!(subject.token)
    assert_equal 0, @user.inventory_item_for(@credit).quantity
  end

  test "a repeated submit changes nothing" do
    plan = plan_for(Weapon.find_by!(name: "Kumokiri"))
    stock(5_000_000)
    token = level_up(plan, { "level" => "20" }).token
    level_up(plan, { "level" => "20" }).apply!(token)
    credits = @user.inventory_item_for(@credit).quantity

    assert_equal :stale, level_up(plan, { "level" => "20" }).apply!(token)
    assert_equal credits, @user.inventory_item_for(@credit).quantity
  end

  test "a changed inventory or missing token is refused" do
    plan = plan_for(Weapon.find_by!(name: "Kumokiri"))
    stock(5_000_000)
    subject = level_up(plan, { "level" => "20" })
    token = subject.token
    @user.inventory_item_for(@credit).update!(quantity: 1)

    assert_equal :stale, subject.apply!(token)
    assert_equal :stale, subject.apply!(nil)
    assert_equal 1, @user.inventory_item_for(@credit).quantity
    assert_equal 1, plan.reload.plan_data["input"]["current_level"]
  end

  test "a token only works for the levels it was made for" do
    plan = plan_for(Resonator.find_by!(name: "Aalto"))
    token = level_up(plan, { "basic_attack" => "3" }).token

    assert_equal :stale, level_up(plan, { "resonance_skill" => "3" }).apply!(token)
  end

  test "nothing is saved when the plan cannot be saved" do
    plan = plan_for(Weapon.find_by!(name: "Kumokiri"))
    stock(5_000_000)
    subject = level_up(plan, { "level" => "20" })
    token = subject.token
    plan.define_singleton_method(:update!) { |*| raise ActiveRecord::RecordInvalid }

    assert_raises(ActiveRecord::RecordInvalid) { subject.apply!(token) }
    assert_equal 5_000_000, @user.inventory_item_for(@credit).quantity
  end

  test "a guest's plan moves and spends the guest's inventory" do
    weapon = Weapon.find_by!(name: "Kumokiri")
    plan = PlanForm.new(subject_type: "Weapon", subject_id: weapon.id).save(nil, "guest-level-up").reload
    guest = Guest.new(token: "guest-level-up")
    guest.save_inventory(@credit.id => 5_000_000)
    subject = level_up(plan, { "level" => "20" }, user: guest)

    assert_equal :leveled_up, subject.apply!(subject.token)
    assert_equal 20, plan.reload.plan_data["input"]["current_level"]
    assert_operator guest.inventory_items.find_by!(material: @credit).quantity, :<, 5_000_000
  end

  test "a missing row and a row at 0 give the same token and result, and a refusal adds no rows" do
    plan = plan_for(Weapon.find_by!(name: "Kumokiri"))
    @user.save_inventory(@credit.id => 5_000_000)
    reached = { "level" => "20" }
    token = level_up(plan, reached).token

    assert_equal :stale, level_up(plan, reached).apply!("wrong")
    assert_equal :stale, level_up(plan, { "level" => "999" }).apply!(token)
    assert_equal 1, @user.inventory_items.count

    InventoryItem.insert_all(Material.ids.map { |id| { user_id: @user.id, material_id: id, quantity: 0 } }, unique_by: [ :user_id, :material_id ])
    assert_equal token, level_up(plan, reached).token
    assert_equal :leveled_up, level_up(plan, reached).apply!(token)
  end

  test "explains levels that cannot be right" do
    plan = plan_for(Weapon.find_by!(name: "Kumokiri"), current_level: 20)
    {
      {} => /Choose at least one/,
      { "level" => "19" } => /from 20 to 90/,
      { "level" => "91" } => /from 20 to 90/,
      { "level" => "3abc" } => /whole number/,
      { "level" => "60" } => /At rank 0 the highest level is 20/,
      { "level" => "20", "ascension_rank" => "2" } => /Rank 2 needs at least level 40/
    }.each do |reached, message|
      subject = level_up(plan, reached)
      assert_not subject.valid?, reached.inspect
      assert_match message, subject.errors.join
    end
  end

  test "only offers what the plan still has to do" do
    plan = plan_for(Resonator.find_by!(name: "Aalto"), current_level: 90, current_ascension_rank: 6,
      basic_attack_current: 10, **PlanLevelUp::NODES.to_h { |node| [ node.to_sym, node == "intro_skill_node_2" ? 1 : 0 ] })
    subject = level_up(plan, { "level" => "1", "basic_attack" => "1", "forte_circuit_node_1" => "1" })

    assert_equal %w[resonance_skill forte_circuit resonance_liberation intro_skill], subject.levels
    assert_equal %w[intro_skill_node_2], subject.nodes
    assert_not subject.valid?
  end
end
