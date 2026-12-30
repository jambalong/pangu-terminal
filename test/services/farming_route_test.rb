require "test_helper"

# Runs worked out by hand from the seeded averages at SOL3 phase 7:
# forgery 6.40 / 8.00 / 1.682 / 0.202 and 4,000 Shell Credit; boss 4.28 and 9,600 Shell Credit,
# 3.57 potions and 3.61 cores (8,000 EXP each); weekly 3.00 and 54,000 Shell Credit, 8.12 cores;
# simulations 82,000 Shell Credit, 78,840 Resonator EXP (4.08 x 8,000 + 2.31 x 20,000).
class FarmingRouteTest < ActiveSupport::TestCase
  setup do
    @set = Material.where(item_group_id: "inert-metallic-drip").order(:rarity).to_a
    @boss = Material.find_by!(name: "Rage Tacet Core")
    @weekly = Material.find_by!(name: "Dreamless Feather")
    @shell = Material.find_by!(name: "Shell Credit")
    @potion = Material.find_by!(name: "Basic Resonance Potion")
  end

  def route(needed, owned: {}, phase: 7)
    needed = needed.transform_keys(&:id)
    owned = owned.transform_keys(&:id)
    missing = SynthesisService.new(owned, needed).reconcile.transform_values { |data| data[:deficit] }.select { |_id, deficit| deficit.positive? }
    deficits = Material.includes(:sources).where(id: missing.keys).index_with { |material| missing[material.id] }
    FarmingRoute.call(needed: needed, owned: owned, deficits: deficits, sol3_phase: phase)
  end

  def runs(result, material) = result[:by_material].fetch(material.id).runs

  test "one five-star forgery material is crafted from what one run gives" do
    # 1 run: 6.4 -> 2; 8 + 2 -> 3; 1.682 + 3 -> 1; 0.202 + 1 = 1.202
    assert_equal 1, runs(route({ @set[3] => 1 }), @set[3])
    # 2 runs: 12.8 -> 4; 16 + 4 -> 6; 3.364 + 6 -> 3; 0.404 + 3 = 3.404
    assert_equal 2, runs(route({ @set[3] => 2 }), @set[3])
  end

  test "spare lower tiers lower the runs, and can remove them" do
    # 27 two-star -> 9 -> 3 -> 1
    result = route({ @set[3] => 1 }, owned: { @set[0] => 27 })
    assert_equal 0, runs(result, @set[3])
    assert_empty result[:locked_ids]

    assert_equal 1, runs(route({ @set[3] => 1 }, owned: { @set[0] => 26 }), @set[3])
  end

  test "materials the plan itself needs are not spare" do
    assert_operator runs(route({ @set[0] => 27, @set[3] => 1 }, owned: { @set[0] => 27 }), @set[3]), :>, 0
  end

  test "Shell Credit from boss and weekly runs is taken off before simulations are added" do
    # 11 boss runs give 105,600 and 2 weekly runs 108,000
    needs = { @boss => 46, @weekly => 6 }
    assert_equal 0, runs(route(needs.merge(@shell => 213_600)), @shell)
    assert_equal 1, runs(route(needs.merge(@shell => 213_601)), @shell)
    assert_equal 2, runs(route(needs.merge(@shell => 213_600 + 82_001)), @shell)
  end

  test "EXP from boss runs counts by the EXP the items hold" do
    # 11 runs x 3.57 potions x 8,000 = 314,160 EXP, 314 basic potions
    assert_equal 0, runs(route({ @boss => 46, @potion => 314 }), @potion)
    assert_equal 1, runs(route({ @boss => 46, @potion => 315 }), @potion)
    # one simulation covers the next 78,840 EXP, up to 393 potions exactly
    assert_equal 1, runs(route({ @boss => 46, @potion => 393 }), @potion)
    assert_equal 2, runs(route({ @boss => 46, @potion => 394 }), @potion)
  end

  test "a forgery set of which nothing drops yet is locked, not free" do
    result = route({ @set[0] => 5, @set[3] => 1 }, phase: 2)

    assert_equal [ @set[0].id, @set[3].id ].sort, result[:locked_ids].sort
    assert_empty result[:stops]
  end

  test "at a phase without drops, tiers that spares cover are not locked" do
    result = route({ @set[1] => 5, @set[3] => 5 }, owned: { @set[0] => 15 }, phase: 2)

    assert_equal [ @set[3].id ], result[:locked_ids]
    assert_equal 0, runs(result, @set[1])
  end

  test "a rarity that does not drop yet is still reached by crafting" do
    result = route({ @set[3] => 1 }, phase: 3)   # only two- and three-star drop

    assert_empty result[:locked_ids]
    # 3 runs: 20.295 -> 6; 5.865 + 6 -> 3; 3 -> 1
    assert_equal 3, runs(result, @set[3])
  end

  test "SOL3 phase 8 uses the newest forgery data, phase 7" do
    needs = { @set[0] => 100, @set[3] => 5, @shell => 500_000 }
    assert_equal runs(route(needs, phase: 7), @set[3]), runs(route(needs, phase: 8), @set[3])
  end

  # Independent check: the chosen forgery runs work and one fewer does not, on real numbers.
  test "forgery runs are enough and not one too many" do
    rates = [ "6.4", "8", "1.682", "0.202" ].map(&:to_r)
    random = Random.new(4)

    40.times do
      needed = [ 40, 40, 60, 70 ].map { |limit| random.rand(1..limit) }
      owned = [ 80, 30, 10, 3 ].map { |limit| random.rand(0..limit) }
      enough = lambda do |count|
        spare = 0
        needed.each_index.all? do |tier|
          left = owned[tier] + rates[tier] * count + spare - needed[tier]
          spare = (left / 3).floor
          left >= 0
        end
      end
      stop = route(@set.zip(needed).to_h, owned: @set.zip(owned).to_h)[:stops].first
      next assert(enough.call(0)) if stop.nil?

      assert enough.call(stop.runs), "#{needed} with #{owned}: #{stop.runs} runs are not enough"
      assert_not enough.call(stop.runs - 1), "#{needed} with #{owned}: #{stop.runs} runs are too many" if stop.runs.positive?
    end
  end
end
