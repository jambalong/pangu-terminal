require "test_helper"

class FinishSoonerTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "finish_sooner@example.com", password: "password123", sol3_phase: 7)
  end

  test "a default Resonator plan: stop the level, stop a skill, but no rank while skills are left" do
    create_plan("Aalto")
    result = finish

    assert_equal 31_920, result[:before][:minutes]
    assert_equal 1, result[:checked]
    assert_equal [ [ :level, 80, 29_040, 480, 12 ], [ :skill, 8, 30_120, 300, 7 ] ], rows(result)
    level, skill = result[:options]
    assert_equal 90, level.from
    assert_equal [ 10, PlanForm::SKILLS ], [ skill.from, skill.skills ]
  end

  test "a Resonator with skills and nodes finished gets the rank option" do
    create_plan("Aalto", **skills_only(current: 10).except(:current_level, :current_ascension_rank))
    result = finish
    rank = result[:options].find { |option| option.kind == :rank }

    assert_equal [ 90, 80, 6 ], [ rank.from, rank.to, rank.rank ]
  end

  test "one skill level or one Forte node left is enough to hold the rank option back" do
    done = skills_only(current: 10).except(:current_level, :current_ascension_rank)

    [ { intro_skill_current: 9 }, { intro_skill_node_2: 1 } ].each do |left|
      @user.plans.destroy_all
      create_plan("Aalto", **done, **left)

      kinds = finish[:options].map(&:kind)
      assert_includes kinds, :level, left.to_s
      assert_not_includes kinds, :rank, left.to_s
    end
  end

  test "no change is tried for a stored plan it cannot read, and the totals still cover it" do
    plan = create_plan("Aalto")
    input = plan.plan_data["input"]
    output = plan.plan_data["output"]
    odd = {
      "target rank 8" => input.merge("target_ascension_rank" => 8),
      "current rank -1" => input.merge("current_ascension_rank" => -1),
      "target level 91" => input.merge("target_level" => 91),
      "current level 0" => input.merge("current_level" => 0),
      "unknown skill" => input.merge("current_skill_levels" => { "zzz" => 1 }),
      "unknown node" => input.merge("forte_node_upgrades" => { "zzz_node_1" => 1 }),
      "skills not a hash" => input.merge("target_skill_levels" => "all"),
      "input an array" => [ 1 ],
      "input a string" => "all",
      "input missing" => nil
    }

    odd.each do |name, value|
      plan.update!(plan_data: { "input" => value, "output" => output })
      result = finish

      assert_empty result[:options], name
      assert_equal 31_920, result[:before][:minutes], name
    end
  end

  test "a plan whose subject is gone is skipped, but still counted" do
    gone = create_plan("Aalto")
    kept = create_plan("Kumokiri", type: Weapon)
    total = OptimizerService.call(user: @user, plans: plans)[:totals][:total_wp]
    gone.update_columns(subject_id: 0)
    result = finish

    assert_equal total, result[:before][:total]
    assert_not_empty result[:options]
    assert result[:options].all? { |option| option.plan == kept }

    # Also when it is the only one that would gain by going first.
    PlanReorderer.call(plans: plans, plan: kept, direction: "up")
    assert finish[:options].none? { |option| option.plan == gone }
  end

  test "a Weapon plan has no skill options" do
    create_plan("Kumokiri", type: Weapon)
    result = finish

    assert_equal 14_880, result[:before][:minutes]
    assert_equal [ [ :rank, 80, 9_360, 920, 23 ], [ :level, 80, 11_040, 640, 16 ] ], rows(result)
  end

  test "a weekly limited plan can save more time than the Waveplates explain" do
    create_plan("Aalto", **skills_only(current: 6))
    result = finish
    option = result[:options].sole

    assert result[:before][:weekly_limited]
    assert_equal 20_160, result[:before][:minutes]
    assert_equal [ [ :skill, 8, 11_280, 300, 7 ] ], rows(result)
    assert_operator option.minutes_saved, :>, option.waveplates_saved * WaveplateTimeline::REGEN_MINUTES
  end

  # The feathers need 3 weeks of claims whatever else happens, and Aalto's plan has
  # no stored input, so no change to it is tried.
  test "only options that save time are shown, and a plan without input is not changed" do
    feather = Material.find_by!(name: "Dreamless Feather")
    Plan.create!(user: @user, subject: Resonator.find_by!(name: "Aalto"),
                 plan_data: { "input" => {}, "output" => { feather.id.to_s => 26 } })
    kumokiri = create_plan("Kumokiri", type: Weapon)
    result = finish
    option = result[:options].sole

    assert_equal 20_160, result[:before][:minutes]
    assert_equal [ :plan_first, kumokiri ], [ option.kind, option.plan ]
    assert_equal [ 20_160, 14_880 ], [ option.before[:minutes], option.after[:minutes] ]
    assert_equal 0, option.runs_saved
  end

  test "skills with the same levels are tried once and all are named" do
    changes = skill_changes_for(current: 1, target: 10)

    assert_equal [ [ PlanForm::SKILLS, 10, 8 ] ], changes
  end

  test "skills with different levels are tried separately, stopping at 8 or else 6" do
    targets = { "basic_attack" => [ 9, 10 ], "resonance_skill" => [ 1, 8 ], "forte_circuit" => [ 7, 8 ],
                "resonance_liberation" => [ 1, 7 ], "intro_skill" => [ 1, 6 ] }
    plan = create_plan("Aalto", **targets.flat_map { |skill, (current, target)|
      [ [ :"#{skill}_current", current ], [ :"#{skill}_target", target ] ]
    }.to_h)

    assert_equal [ [ [ "basic_attack" ], 10, 9 ], [ [ "resonance_skill" ], 8, 6 ], [ [ "forte_circuit" ], 8, 7 ],
                   [ [ "resonance_liberation" ], 7, 6 ] ], skill_changes(plan)
  end

  test "a skill with a target of 6 or less, or already reached, is left alone" do
    assert_empty skill_changes_for(current: 1, target: 6)
    assert_empty skill_changes_for(current: 10, target: 10)
  end

  test "nothing is offered when everything is owned" do
    plan = create_plan("Aalto")
    plan.plan_data["output"].each_key do |material_id|
      @user.inventory_item_for(Material.find(material_id)).update!(quantity: 10_000_000)
    end
    result = finish

    assert result[:before][:ready]
    assert_empty result[:options]
    assert_equal 1, result[:checked]
    assert_equal 1, optimizer_runs { finish }, "no change is tried"
  end

  test "nothing is offered when the banked Waveplates cover the need" do
    create_plan("Kumokiri", type: Weapon, target_level: 2, target_ascension_rank: 0)

    assert_not finish[:before][:ready]
    result = finish(banked: 240)
    assert result[:before][:ready]
    assert_empty result[:options]
  end

  test "at most four options, the most time saved first" do
    Resonator.order(:id).first(5).each { |resonator| create_plan(resonator.name) }
    options = finish[:options]

    assert_equal FinishSooner::MAX_OPTIONS, options.size
    assert_equal options.map(&:minutes_saved).sort.reverse, options.map(&:minutes_saved)
    assert options.all? { |option| option.minutes_saved.positive? }
  end

  test "above twelve plans the first twelve are checked and the totals still cover all" do
    Resonator.order(:id).first(13).each { |resonator| create_plan(resonator.name) }
    result = finish
    total = OptimizerService.call(user: @user, plans: plans)[:totals][:total_wp]

    assert_equal 12, result[:checked]
    assert_equal total, result[:before][:total]
    assert_not_includes result[:options].map(&:kind), :plan_first
    assert result[:options].all? { |option| plans.first(12).include?(option.plan) }
  end

  test "stays within a bounded number of queries and optimizer runs" do
    worst = PlanForm::SKILLS.each_with_index.to_h { |skill, index| [ :"#{skill}_current", index + 1 ] }
    Resonator.order(:id).first(12).each { |resonator| create_plan(resonator.name, **worst) }

    # Measured at 28, 39 and 58 queries.
    { 1 => 35, 5 => 48, 12 => 70 }.each do |size, limit|
      selection = plans.first(size)
      count = 0
      counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
      ActiveRecord::Base.connection.clear_query_cache # as cold as a new request
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { finish(selection) }

      assert_operator count, :<=, limit, "#{size} plans"
    end

    assert_operator optimizer_runs { finish }, :<=, 120
  end

  test "works for a guest" do
    guest = Guest.new(token: "finish-sooner-guest", sol3_phase: 7)
    PlanForm.new(subject_type: "Resonator", subject_id: Resonator.find_by!(name: "Aalto").id).save(nil, guest.token)
    result = FinishSooner.call(user: guest, plans: guest.plans.preload(:subject).by_priority)

    assert_equal 31_920, result[:before][:minutes]
    assert_equal [ :level, :skill ], result[:options].map(&:kind)
  end

  private

  def create_plan(name, type: Resonator, **attributes)
    PlanForm.new(subject_type: type.name, subject_id: type.find_by!(name: name).id, **attributes).save(@user, nil)
  end

  # Level and rank done and no Forte nodes: only the skills are left.
  def skills_only(current:, target: 10)
    PlanForm::SKILLS.each_with_object({ current_level: 90, current_ascension_rank: 6 }) do |skill, attributes|
      attributes.merge!("#{skill}_current": current, "#{skill}_target": target,
                        "#{skill}_node_1": 0, "#{skill}_node_2": 0)
    end
  end

  def plans = @user.plans.preload(:subject).by_priority.to_a

  def finish(selection = plans, banked: 0)
    FinishSooner.call(user: @user, plans: selection, banked: banked)
  end

  def rows(result)
    result[:options].map do |option|
      [ option.kind, option.to, option.after[:minutes], option.waveplates_saved, option.runs_saved ]
    end
  end

  # [ skills, from, to ] of each skill change tried for the plan.
  def skill_changes(plan)
    changes = FinishSooner.new(user: @user, plans: [ plan ]).send(:changes, plan)
    changes.select { |change| change.kind == :skill }.map { |change| [ change.skills, change.from, change.to ] }
  end

  # For an unsaved plan with every skill at the same levels.
  def skill_changes_for(current:, target:)
    input = { "current_level" => 1, "target_level" => 90, "current_ascension_rank" => 0, "target_ascension_rank" => 6,
              "current_skill_levels" => PlanForm::SKILLS.index_with(current),
              "target_skill_levels" => PlanForm::SKILLS.index_with(target) }
    skill_changes(Plan.new(subject: Resonator.find_by!(name: "Aalto"), plan_data: { "input" => input }))
  end

  def optimizer_runs
    runs = 0
    original = OptimizerService.method(:call)
    OptimizerService.define_singleton_method(:call) do |**arguments|
      runs += 1
      original.call(**arguments)
    end
    yield
    runs
  ensure
    OptimizerService.singleton_class.remove_method(:call)
  end
end
