require "test_helper"

class WaveplateSummaryServiceTest < ActiveSupport::TestCase
  SIMULATIONS = [ "B.1.N.G.O.", "Gladiator's Portrait", "Simulation Training" ].freeze

  test "estimates each material on its own, in material order" do
    result = summary({ "Cadence Bud" => 10, "Basic Energy Core" => 1000, "Shell Credit" => 25_480, "LF Whisperin Core" => 6 }, phase: 5)

    assert_equal %w[shell_credit basic_energy_core cadence_bud], result.keys
    assert_equal({ deficit: 10, source_type: "forgery_challenge", sources: [ "Abyss of Sacrifice", "Moonlit Groves" ],
                   estimated_runs: 3, waveplate_cost: 120 }, result["cadence_bud"])
    assert_equal SIMULATIONS, result["shell_credit"][:sources]
    assert_equal [ 1, 40 ], result["shell_credit"].values_at(:estimated_runs, :waveplate_cost)
  end

  test "EXP counts every rarity a run gives, by the EXP it holds" do
    simulation = Source.find_by!(name: "Simulation Training")
    items = Material.where(material_type: "weapon_exp").index_by(&:rarity)
    exp = DropRate.where(source: simulation, material_type: "weapon_exp", sol3_phase: 5).sum { |rate| rate.avg_quantity * items[rate.rarity].exp_value }
    basic = Material.find_by!(name: "Basic Energy Core")

    [ 1, 1000 ].each do |quantity|
      expected = (quantity * basic.exp_value / exp).ceil
      assert_equal expected, summary({ basic.name => quantity }, phase: 5)["basic_energy_core"][:estimated_runs]
    end
  end

  test "leaves out what does not drop at the phase, and uses the newest known rates" do
    needs = { "Cadence Bud" => 10 }

    assert_empty summary(needs, phase: 2)
    assert_equal summary(needs, phase: 7), summary(needs, phase: 8)
  end

  test "takes off what is owned, but not what could be crafted" do
    seed, bud = %w[Seed Bud].map { |tier| Material.find_by!(name: "Cadence #{tier}") }

    assert_equal 4, summary({ bud.name => 10 }, phase: 5, owned: { bud.id => 6 })["cadence_bud"][:deficit]
    assert_equal 10, summary({ bud.name => 10 }, phase: 5, owned: { seed.id => 90 })["cadence_bud"][:deficit]
    assert_empty summary({ bud.name => 10 }, phase: 5, owned: { bud.id => 10 })
  end

  private

  def summary(needs, phase:, owned: {})
    output = needs.to_h { |name, quantity| [ Material.find_by!(name: name).id.to_s, quantity ] }
    WaveplateSummaryService.call(Plan.new(plan_data: { "output" => output }), phase, owned)
  end
end
