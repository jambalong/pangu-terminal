require "test_helper"

class FarmingAdvisorServiceTest < ActiveSupport::TestCase
  setup do
    @shell_credit = Material.find_by!(name: "Shell Credit")
    @lf_whisperin_core = Material.find_by!(name: "LF Whisperin Core")

    @results = {
      @shell_credit.id => {
        material: @shell_credit,
        deficit: 25480,
        sources: { "Simulation Training" => { estimated_runs: 6, waveplate_cost: 240 } }
      },
      @lf_whisperin_core.id => {
        material: @lf_whisperin_core,
        deficit: 6,
        sources: { "Forgery Challenge" => { estimated_runs: 2, waveplate_cost: 80 } }
      }
    }

    @farming_priority = [
      { source_label: "Simulation Challenge", source_type: "simulation_challenge", material_count: 1, waveplate_cost: 40 },
      { source_label: "Forgery Challenge", source_type: "forgery_challenge", material_count: 1, waveplate_cost: 40 }
    ]

    @chain_coverage = {}
  end

  test "returns stub advice string" do
    result = FarmingAdvisorService.call(
      results: @results,
      farming_priority: @farming_priority,
      chain_coverage: @chain_coverage
    )

    assert_equal "Stub farming advice.", result
  end

  # Swaps in a real cache and a counting LlmClient.ask; the suite default is a null store.
  def with_cache_and_llm(responses)
    original_cache = Rails.cache
    original_ask = LlmClient.method(:ask)
    calls = []
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    LlmClient.define_singleton_method(:ask) { |prompt| calls << prompt; responses.shift }
    yield calls
  ensure
    LlmClient.define_singleton_method(:ask, original_ask)
    Rails.cache = original_cache
  end

  def advise
    FarmingAdvisorService.call(
      results: @results,
      farming_priority: @farming_priority,
      chain_coverage: @chain_coverage
    )
  end

  test "caches advice for identical optimizer state" do
    with_cache_and_llm([ "First advice.", "Second advice." ]) do |calls|
      assert_equal "First advice.", advise
      assert_equal "First advice.", advise
      assert_equal 1, calls.size
    end
  end

  test "asks again when the deficits change" do
    with_cache_and_llm([ "First advice.", "Second advice." ]) do |calls|
      assert_equal "First advice.", advise
      @results[@shell_credit.id][:deficit] = 100
      assert_equal "Second advice.", advise
      assert_equal 2, calls.size
    end
  end

  test "does not cache the fallback message" do
    with_cache_and_llm([ LlmClient::FALLBACK_MESSAGE, "Recovered advice." ]) do |calls|
      assert_equal LlmClient::FALLBACK_MESSAGE, advise
      assert_equal "Recovered advice.", advise
      assert_equal 2, calls.size
    end
  end

  test "returns nil when results are blank" do
    result = FarmingAdvisorService.call(
      results: {},
      farming_priority: @farming_priority,
      chain_coverage: @chain_coverage
    )

    assert_nil result
  end

  test "still runs when farming priority is blank" do
    result = FarmingAdvisorService.call(
      results: @results,
      farming_priority: [],
      chain_coverage: @chain_coverage
    )

    assert_equal "Stub farming advice.", result
  end

  test "includes material type in formatted deficits" do
    service = FarmingAdvisorService.new(
      results: @results,
      farming_priority: @farming_priority,
      chain_coverage: @chain_coverage
    )

    prompt = service.send(:prompt)
    assert_match @shell_credit.material_type, prompt
  end

  test "includes chain coverage in formatted deficits when present" do
    cadence_blossom = Material.find_by!(name: "Cadence Blossom")
    results_with_synth = {
      cadence_blossom.id => {
        material: cadence_blossom,
        deficit: 3,
        sources: { "Forgery Challenge" => { estimated_runs: 2, waveplate_cost: 80 } }
      }
    }
    chain_coverage = { cadence_blossom.id => 3 }

    service = FarmingAdvisorService.new(
      results: results_with_synth,
      farming_priority: @farming_priority,
      chain_coverage: chain_coverage
    )

    prompt = service.send(:prompt)
    assert_match "synthesis fully covers this deficit -- no farming needed", prompt
  end

  def advisor(plan_names)
    FarmingAdvisorService.new(results: @results, farming_priority: @farming_priority, chain_coverage: @chain_coverage, plan_names: plan_names)
  end

  test "a single plan's prompt has no priority note and is unchanged by plan names" do
    without_names = FarmingAdvisorService.new(results: @results, farming_priority: @farming_priority, chain_coverage: @chain_coverage)

    assert_equal without_names.cache_key, advisor([ "Aemeath" ]).cache_key
    assert_not_includes advisor([ "Aemeath" ]).send(:prompt), "priority order"
  end

  test "several plans put their priority order into the prompt" do
    prompt = advisor([ "Aemeath", "Kumokiri" ]).send(:prompt)

    assert_includes prompt, "plans in priority order (earlier plans come first): 1. Aemeath, 2. Kumokiri."
    assert_includes prompt, "favor the materials the earlier plans need"
  end

  test "reordering the plans changes the advice key, so it is regenerated" do
    assert_not_equal advisor([ "Aemeath", "Kumokiri" ]).cache_key, advisor([ "Kumokiri", "Aemeath" ]).cache_key
  end

  test "the prompt keeps its structure with and without the note" do
    plain = advisor([]).send(:prompt)
    noted = advisor([ "A", "B" ]).send(:prompt)

    assert_match(/synthesis opportunities:\n\S.*\n\nNote: materials/m, plain)
    assert_match(/priority order[^\n]*\nWhen two farming options[^\n]*\n\nNote: materials/, noted)
    assert plain.lines.all? { |line| line == "\n" || !line.start_with?(" ") }, "no stray indentation"
  end

  test "says a material without any source cannot be farmed, whatever its type" do
    code = Material.find_by!(name: "Mysterious Code")
    service = FarmingAdvisorService.new(results: { code.id => { material: code, deficit: 5, sources: {} } }, farming_priority: [], chain_coverage: {})

    assert_match(/Mysterious Code \(rarity 5, type: boss_drop\): deficit 5 \[no Waveplate source, not dropped by any challenge or boss/, service.send(:format_deficits))
  end

  test "says a material does not drop at the Rover's phase yet" do
    storm = Material.find_by!(name: "Storm-Etched Stone")
    service = FarmingAdvisorService.new(results: { storm.id => { material: storm, deficit: 5, sources: {} } }, farming_priority: [], chain_coverage: {})

    assert_match(/Storm-Etched Stone .*deficit 5 \[does not drop at the Rover's SOL3 phase yet\]/, service.send(:format_deficits))
  end

  test "the prompt describes the optimizer's own run counts without contradicting them" do
    user = User.create!(email: "advisor_route@example.com", password: "password123", sol3_phase: 7)
    needs = { "Rage Tacet Core" => 46, "Shell Credit" => 50_000, "Basic Energy Core" => 1_000, "Storm-Etched Stone" => 1, "Cadence Blossom" => 1 }
    plan = Plan.create!(user: user, subject: Weapon.first, plan_data: { "input" => {}, "output" => needs.to_h { |name, quantity| [ Material.find_by!(name: name).id.to_s, quantity ] } })
    user.inventory_item_for(Material.find_by!(name: "Cadence Seed")).update!(quantity: 500)

    lines = FarmingAdvisorService.for(user: user, plan: plan).send(:format_deficits).lines.index_by { |line| line[/\A- ([^(]+) \(/, 1] }

    assert_match(/estimated 11 runs at Inferno Rider$/, lines["Rage Tacet Core"].chomp)
    assert_match(/deficit 50000, fully covered by what the other runs listed here also give -- no farming needed$/, lines["Shell Credit"].chomp)
    assert_match(/after subtracting about 317 that the other runs give/, lines["Basic Energy Core"])
    assert_match(/estimated 1 run at .* \(one shared count for every rarity of this set, synthesis included\)$/, lines["Storm-Etched Stone"].chomp)
    assert_match(/fully covered by synthesis from lower tiers the Rover owns/, lines["Cadence Blossom"])
  end

  # Run counts already include crafting, so spares must not be offered a second time.
  test "a forgery estimate does not also say how much synthesis can cover" do
    user = User.create!(email: "advisor_spares@example.com", password: "password123", sol3_phase: 7)
    set = Material.where(item_group_id: Material.find_by!(name: "Cadence Seed").item_group_id).order(:rarity)
    plan = Plan.create!(user: user, subject: Weapon.first, plan_data: { "input" => {}, "output" => set.map { |m| m.id.to_s }.zip([ 1, 1, 1, 10 ]).to_h })
    user.inventory_item_for(set.first).update!(quantity: 81)

    line = FarmingAdvisorService.for(user: user, plan: plan).send(:format_deficits).lines.find { |text| text.include?(set.last.name) }

    assert_operator OptimizerService.call(user: user, plan: plan)[:chain_coverage][set.last.id], :>, 0
    assert_match(/estimated 5 runs at .*synthesis included\)$/, line.chomp)
  end

  test "the prompt lists every place that needs runs once and asks for all of them" do
    user = User.create!(email: "advisor_runs@example.com", password: "password123", sol3_phase: 6)
    needs = { "Cagebreaker's Slough" => 46, "To Tomorrow" => 26, "Rain-Etched Stone" => 25, "Drizzle-Etched Stone" => 28,
              "Shower-Etched Stone" => 55, "Storm-Etched Stone" => 67, "Shell Credit" => 553_282, "Basic Resonance Potion" => 1_238 }
    plan = Plan.create!(user: user, subject: Weapon.first, plan_data: { "input" => {}, "output" => needs.to_h { |name, quantity| [ Material.find_by!(name: name).id.to_s, quantity ] } })
    service = FarmingAdvisorService.for(user: user, plan: plan)

    # The owner's live result on 2026-12-29: 109 runs in four places; Shell Credit needs none.
    runs = service.send(:format_runs).lines(chomp: true)
    assert_equal [ "- Ceto the Lost Beast: 15 runs for Cagebreaker's Slough", "- Midnight Tempest: 70 runs for the forgery set",
                   "- Satoris: 11 runs for To Tomorrow" ], runs.grep_v(/Resonance Potion/).sort
    assert_equal 1, runs.grep(/: 13 runs for Basic Resonance Potion$/).size
    # Separate simulations at one place share its line.
    plan.update!(plan_data: { "input" => {}, "output" => { Material.find_by!(name: "Shell Credit").id.to_s => 100_000, Material.find_by!(name: "Basic Energy Core").id.to_s => 10 } })
    assert_match(/\A- [^:\n]+: 2 runs for Shell Credit, 1 run for Basic Energy Core\z/, FarmingAdvisorService.for(user: user, plan: plan).send(:format_runs))
    prompt = service.send(:prompt)
    assert_includes prompt, "Mention every place in the runs needed list"
    assert_includes prompt, "Boss Challenge (boss_drop) materials have no weekly limit"
  end

  # The owner's live advice on 2026-12-30 repeated every place in a list at the end
  # and said to finish 11 weekly runs before farming anything else.
  test "the prompt asks for one short paragraph and does not queue farming behind weekly runs" do
    prompt = advisor([]).send(:prompt)

    assert_includes prompt, "one short paragraph of at most 5 sentences"
    assert_includes prompt, "with its number of runs exactly once"
    assert_includes prompt, "no lists, no headings, and no summary at the end"
    assert_includes prompt, "claim #{WaveplateTimeline::WEEKLY_CLAIMS} each week and farm the other places in between"
  end
end
