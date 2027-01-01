require "test_helper"

class OptimizerServiceTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "optimizer_service@example.com", password: "password123", sol3_phase: 3)
    @shell_credit = Material.find_by!(name: "Shell Credit")
    @basic_energy_core = Material.find_by!(name: "Basic Energy Core")
    @lf_whisperin_core = Material.find_by!(name: "LF Whisperin Core")

    @plan = Plan.create!(
      user: @user,
      subject: Weapon.find_by!(name: "Kumokiri"),
      plan_data: {
        "input" => {},
        "output" => {
          @shell_credit.id.to_s => 25480,
          @basic_energy_core.id.to_s => 38,
          @lf_whisperin_core.id.to_s => 6
        }
      }
    )
  end

  test "returns results, chain coverage and totals for deficit materials" do
    result = OptimizerService.call(user: @user, plan: @plan)

    assert_equal [ @shell_credit.id, @basic_energy_core.id, @lf_whisperin_core.id ].sort, result[:results].keys.sort
    assert_equal 25480, result[:results][@shell_credit.id][:deficit]
    assert_kind_of Hash, result[:chain_coverage]
    assert_operator result[:totals][:total_runs], :>, 0
    assert_operator result[:totals][:total_wp], :>, 0
  end

  test "excludes materials the inventory already covers" do
    @user.inventory_item_for(@shell_credit).update!(quantity: 25480)

    result = OptimizerService.call(user: @user, plan: @plan)

    assert_not_includes result[:results].keys, @shell_credit.id
  end

  test "returns empty results for a plan without output" do
    @plan.update!(plan_data: { "input" => {}, "output" => {} })

    result = OptimizerService.call(user: @user, plan: @plan)

    assert_empty result[:results]
    assert_equal({ total_runs: 0, total_wp: 0 }, result[:totals])
  end

  test "the places add up to the totals" do
    @user.update!(sol3_phase: 7)
    @plan.update!(plan_data: PlanForm.new(subject_type: "Resonator", subject_id: Resonator.find_by!(name: "Chisa").id).plan_data)

    result = OptimizerService.call(user: @user, plan: @plan)

    stops = result[:places].map { |place| place[:stop] }
    assert_equal result[:totals][:total_runs], stops.sum(&:runs)
    assert_equal result[:totals][:total_wp], stops.sum(&:waveplates)
  end

  test "a forgery set is one place with all its materials" do
    @user.update!(sol3_phase: 7)
    group_id = Material.find_by!(name: "Storm-Etched Stone").item_group_id
    set = Material.where(material_type: "forgery_drop", item_group_id: group_id).to_a
    @plan.update!(plan_data: { "input" => {}, "output" => set.to_h { |material| [ material.id.to_s, 3 ] } })

    result = OptimizerService.call(user: @user, plan: @plan)

    assert_operator set.size, :>, 1
    assert_equal set.map(&:id).sort, result[:places].sole[:material_ids].sort
  end

  test "stays within a bounded number of queries" do
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      OptimizerService.call(user: @user, plan: @plan)
    end
    # Measured at 11 for these three materials; a jump means a new N+1.
    assert_operator count, :<=, 15
  end

  test "several plans are summed so a shared material is counted once" do
    other_weapon = Weapon.where.not(id: @plan.subject_id).first
    other = Plan.create!(
      user: @user, subject: other_weapon,
      plan_data: { "input" => {}, "output" => { @shell_credit.id.to_s => 1000, @basic_energy_core.id.to_s => 2 } }
    )

    combined = OptimizerService.call(user: @user, plans: [ @plan, other ])

    assert_equal 25480 + 1000, combined[:results][@shell_credit.id][:deficit]
    assert_equal 38 + 2, combined[:results][@basic_energy_core.id][:deficit]
    assert_equal 6, combined[:results][@lf_whisperin_core.id][:deficit]
  end

  test "inventory is subtracted once from the combined need" do
    other = Plan.create!(
      user: @user, subject: Weapon.where.not(id: @plan.subject_id).first,
      plan_data: { "input" => {}, "output" => { @shell_credit.id.to_s => 1000 } }
    )
    @user.inventory_item_for(@shell_credit).update!(quantity: 20000)

    combined = OptimizerService.call(user: @user, plans: [ @plan, other ])

    assert_equal 25480 + 1000 - 20000, combined[:results][@shell_credit.id][:deficit]
  end

  test "a plan with no output and an empty list are tolerated" do
    blank = Plan.create!(user: @user, subject: Weapon.where.not(id: @plan.subject_id).first, plan_data: { "input" => {} })

    assert_equal OptimizerService.call(user: @user, plans: [ @plan ])[:results].keys.sort,
                 OptimizerService.call(user: @user, plans: [ @plan, blank ])[:results].keys.sort
    assert_equal({}, OptimizerService.call(user: @user, plans: [])[:results])
  end

  test "the single-plan keyword still works" do
    assert_equal OptimizerService.call(user: @user, plan: @plan)[:results].keys,
                 OptimizerService.call(user: @user, plans: [ @plan ])[:results].keys
  end

  test "many plans do not add queries per plan" do
    plans = Weapon.where.not(id: @plan.subject_id).limit(3).map do |weapon|
      Plan.create!(user: @user, subject: weapon, plan_data: { "input" => {}, "output" => { @shell_credit.id.to_s => 10 } })
    end
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      OptimizerService.call(user: @user, plans: [ @plan ] + plans)
    end
    assert_operator count, :<=, 15
  end

  test "forgery runs for two weapon types are added, not shared" do
    materials = [ "Rain-Etched Stone", "Fractured Shell" ].map { |name| Material.find_by!(name: name) }
    plans = %w[Anna Lucielle].zip(materials).map do |name, material|
      Plan.create!(
        user: @user, subject: Resonator.find_by!(name: name),
        plan_data: { "input" => {}, "output" => { material.id.to_s => 25 } }
      )
    end

    single_runs = plans.map { |plan| OptimizerService.call(user: @user, plan: plan)[:totals][:total_runs] }
    combined = OptimizerService.call(user: @user, plans: plans)[:totals]

    assert_operator single_runs.min, :>, 0
    assert_equal single_runs.sum, combined[:total_runs]
    assert_equal single_runs.sum * 40, combined[:total_wp]
  end

  # Farming Priority breaks ties by this order, so it must not follow the plans' order.
  test "results are in material id order, however the plans list them" do
    @user.update!(sol3_phase: 7)
    first, second = [ "Rage Tacet Core", "Dreamless Feather" ].map { |name| Material.find_by!(name: name) }.sort_by(&:id)
    plans = [ second, first ].zip(Weapon.where.not(id: @plan.subject_id).limit(2)).map do |material, weapon|
      Plan.create!(user: @user, subject: weapon, plan_data: { "input" => {}, "output" => { material.id.to_s => 3 } })
    end

    results = OptimizerService.call(user: @user, plans: plans)[:results]
    priority = FarmingPriorityService.call(results)

    assert_equal [ first.id, second.id ], results.keys
    assert_equal 1, priority.map { |entry| entry.values_at(:material_count, :waveplate_cost) }.uniq.size, "a tie"
    assert_equal [ first, second ].map { |material| results[material.id][:sources].values.first[:source_type] },
                 priority.map { |entry| entry[:source_type] }
  end

  test "only weekly bosses count towards the weekly claim limit" do
    @user.update!(sol3_phase: 7)
    needs = { "Rage Tacet Core" => 46, "Dreamless Feather" => 26, "Storm-Etched Stone" => 1 }   # 11, 9 and 1 runs
    @plan.update!(plan_data: { "input" => {}, "output" => needs.to_h { |name, quantity| [ Material.find_by!(name: name).id.to_s, quantity ] } })

    assert_equal 9, OptimizerService.call(user: @user, plan: @plan)[:weekly_runs]
  end

  # Each case: what is needed and the runs the total should show at SOL3 phase 7.
  test "a material with several sources is farmed at one of them" do
    assert_total_runs({ "Waveworn Residue 210" => 25 }, 4)   # 25 / 6.40, two sources
    assert_total_runs({ "Shell Credit" => 1_000_000 }, 13)   # 1,000,000 / 82,000, three sources
    assert_total_runs({ "Rain-Etched Stone" => 25 }, 4)      # 25 / 6.40, one source
  end

  # 4 runs give 25.6 / 32 / 6.7 / 0.8. The 32 three-star craft into 10, and the 16 four-star into 5.
  test "a forgery set is one farm and lower rarities craft into higher ones" do
    assert_total_runs({ "Waveworn Residue 210" => 25, "Waveworn Residue 239" => 2 }, 4)
  end

  test "Shell Credit, Resonator EXP and Weapon EXP are separate runs at the same place" do
    needs = { "Shell Credit" => 1_000_000, "Basic Resonance Potion" => 1_000, "Basic Energy Core" => 1_000 }
    separately = needs.sum { |name, quantity| totals_for({ name => quantity })[:total_runs] }

    assert_total_runs(needs, separately)
  end

  private

  def totals_for(needs)
    @user.update!(sol3_phase: 7)
    output = needs.to_h { |name, quantity| [ Material.find_by!(name: name).id.to_s, quantity ] }
    @plan.update!(plan_data: { "input" => {}, "output" => output })
    OptimizerService.call(user: @user, plan: @plan)[:totals]
  end

  def assert_total_runs(needs, runs)
    assert_equal({ total_runs: runs, total_wp: runs * 40 }, totals_for(needs), needs.keys.to_sentence)
  end
end
