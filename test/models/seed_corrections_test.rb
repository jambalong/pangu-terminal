require "test_helper"

# Values that were seeded wrong once, checked against the game client data on
# 2026-12-28 (bin/rails game_data:check). Totals are level 1 to max, all Forte nodes.
class SeedCorrectionsTest < ActiveSupport::TestCase
  ROVERS = %w[Rover-Aero Rover-Electro Rover-Havoc Rover-Spectro].freeze

  def totals(name)
    skills = %i[basic_attack resonance_skill forte_circuit resonance_liberation intro_skill]
    ResonatorAscensionPlanner.call(resonator: Resonator.find_by!(name: name), current_level: 1, target_level: 90,
      current_ascension_rank: 0, target_ascension_rank: 6, current_skill_levels: skills.index_with(1), target_skill_levels: skills.index_with(10),
      forte_node_upgrades: ResonatorAscensionPlanner::FORTE_NODES_MAP.keys.index_with(1)).transform_keys { |id| Material.find(id).name }
  end

  test "Jinhsi is a Broadblade Resonator" do
    assert_equal "Broadblade", Resonator.find_by!(name: "Jinhsi").weapon_type
    assert_equal 67, totals("Jinhsi")["Waveworn Residue 239"]
  end

  test "every Rover needs Mysterious Code to ascend" do
    ROVERS.each { |name| assert_equal 5, totals(name)["Mysterious Code"], name }
  end

  test "Rover-Electro uses the Polarizer forgery set" do
    assert_equal 67, totals("Rover-Electro")["Layered Wing Polarizer"]
  end

  test "Rover-Aero ascends with Whisperin Cores and levels skills with Tidal Residuum Cores" do
    aero = totals("Rover-Aero")
    assert_equal [ 4, 12, 12, 4 ], aero.values_at("LF Whisperin Core", "MF Whisperin Core", "HF Whisperin Core", "FF Whisperin Core")
    assert_equal [ 25, 28, 40, 57 ], aero.values_at("LF Tidal Residuum Core", "MF Tidal Residuum Core", "HF Tidal Residuum Core", "FF Tidal Residuum Core")
  end

  test "Cartethyia's second stat bonus is HP" do
    assert_equal "/images/forte/stats/hp.avif", Resonator.find_by!(name: "Cartethyia").forte_icons.dig("stat_icons", "stat_b")
  end
end
