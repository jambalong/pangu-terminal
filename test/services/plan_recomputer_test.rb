require "test_helper"

class PlanRecomputerTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "recompute@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
    @resonator = Resonator.find_by!(name: "Chisa")
    @shell_credit = Material.find_by!(name: "Shell Credit")

    @weapon_plan = PlanForm.new(
      subject_type: "Weapon", subject_id: @weapon.id,
      current_level: 1, target_level: 20, current_ascension_rank: 0, target_ascension_rank: 1
    ).save(@user, nil)
    @resonator_plan = PlanForm.new(
      subject_type: "Resonator", subject_id: @resonator.id,
      current_level: 1, target_level: 40, current_ascension_rank: 0, target_ascension_rank: 2
    ).save(@user, nil)
  end

  # Simulates a plan saved while the planner had a bug.
  def make_stale(plan, material_id, wrong_quantity)
    data = plan.reload.plan_data.deep_dup
    @correct = data["output"][material_id.to_s]
    data["output"][material_id.to_s] = wrong_quantity
    plan.update_columns(plan_data: data)
  end

  test "plans computed by the current planner are unchanged" do
    result = PlanRecomputer.call(scope: Plan.where(user: @user), apply: true)

    assert_empty result[:changed]
    assert_empty result[:failed]
    assert_equal 2, result[:unchanged]
  end

  test "dry run reports stale plans without writing" do
    make_stale(@weapon_plan, @shell_credit.id, 1)

    result = PlanRecomputer.call(scope: Plan.where(user: @user))

    assert_equal 1, result[:changed].size
    change = result[:changed].first
    assert_equal @weapon_plan.id, change[:plan_id]
    assert_equal @weapon.name, change[:subject]
    assert_equal [ 1, @correct ], change[:diff][@shell_credit.id]
    assert_equal 1, @weapon_plan.reload.plan_data["output"][@shell_credit.id.to_s]
  end

  test "apply rewrites stale plans and leaves the others alone" do
    make_stale(@weapon_plan, @shell_credit.id, 1)
    untouched_updated_at = @resonator_plan.reload.updated_at

    PlanRecomputer.call(scope: Plan.where(user: @user), apply: true)

    assert_equal @correct, @weapon_plan.reload.plan_data["output"][@shell_credit.id.to_s]
    assert_equal untouched_updated_at, @resonator_plan.reload.updated_at
    assert_empty PlanRecomputer.call(scope: Plan.where(user: @user))[:changed]
  end

  test "recomputes resonator plans from stored skill and forte input" do
    make_stale(@resonator_plan, @shell_credit.id, 5)

    result = PlanRecomputer.call(scope: Plan.where(id: @resonator_plan.id), apply: true)

    assert_equal [ @resonator_plan.id ], result[:changed].map { |c| c[:plan_id] }
    assert_equal @correct, @resonator_plan.reload.plan_data["output"][@shell_credit.id.to_s]
  end

  test "keeps the stored input when it rewrites a plan" do
    input_before = @weapon_plan.plan_data["input"]
    make_stale(@weapon_plan, @shell_credit.id, 1)

    PlanRecomputer.call(scope: Plan.where(id: @weapon_plan.id), apply: true)

    assert_equal input_before, @weapon_plan.reload.plan_data["input"]
  end

  test "recomputes guest plans too" do
    guest_plan = PlanForm.new(
      subject_type: "Weapon", subject_id: @weapon.id,
      current_level: 1, target_level: 20, current_ascension_rank: 0, target_ascension_rank: 1
    ).save(nil, "guest-token")
    make_stale(guest_plan, @shell_credit.id, 1)

    result = PlanRecomputer.call(scope: Plan.where(guest_token: "guest-token"), apply: true)

    assert_equal [ guest_plan.id ], result[:changed].map { |c| c[:plan_id] }
    assert_nil guest_plan.reload.user_id
  end

  test "an edit saved after the plans were loaded is kept" do
    loaded = Plan.find(@weapon_plan.id)
    make_stale(@weapon_plan, @shell_credit.id, 1)
    data = @weapon_plan.reload.plan_data.deep_dup
    data["input"]["current_level"] = 10
    @weapon_plan.update_columns(plan_data: data)

    scope = Object.new
    scope.define_singleton_method(:includes) { |*| self }
    scope.define_singleton_method(:find_each) { |&block| block.call(loaded) }
    PlanRecomputer.call(scope: scope, apply: true)

    stored = @weapon_plan.reload.plan_data
    assert_equal 10, stored["input"]["current_level"]
    assert_operator stored["output"][@shell_credit.id.to_s], :<, @correct
    assert_operator stored["output"][@shell_credit.id.to_s], :>, 1
  end

  test "reports plans whose stored input no longer validates instead of raising" do
    data = @weapon_plan.plan_data.deep_dup
    data["input"]["target_level"] = 1000
    @weapon_plan.update_columns(plan_data: data)

    result = PlanRecomputer.call(scope: Plan.where(id: @weapon_plan.id), apply: true)

    assert_equal [ @weapon_plan.id ], result[:failed].map { |f| f[:plan_id] }
    assert_empty result[:changed]
    assert_equal 1000, @weapon_plan.reload.plan_data["input"]["target_level"]
  end

  test "a plan with an unmapped material fails and keeps its stored quantities, in every environment" do
    WeaponMaterialMap.where(weapon: @weapon).delete_all
    stored = @weapon_plan.reload.plan_data

    [ true, false ].each do |debug_mode|
      result = with_error_debug_mode(debug_mode) { PlanRecomputer.call(scope: Plan.where(user: @user), apply: true) }

      assert_equal [ @weapon_plan.id ], result[:failed].map { |failure| failure[:plan_id] }
      assert_match(/No material for Kumokiri: enemy_drop rarity 2/, result[:failed].first[:error])
      assert_empty result[:changed]
      assert_equal 1, result[:unchanged]
      assert_equal stored, @weapon_plan.reload.plan_data
    end
  end

  private

  def with_error_debug_mode(value)
    previous, Rails.error.debug_mode = Rails.error.debug_mode, value
    yield
  ensure
    Rails.error.debug_mode = previous
  end
end
