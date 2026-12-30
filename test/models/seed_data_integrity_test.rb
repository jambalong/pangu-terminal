require "test_helper"

# Guards against half-finished game data updates: every Resonator and weapon
# must resolve to a complete set of materials after seeding.
class SeedDataIntegrityTest < ActiveSupport::TestCase
  test "every resonator maps boss, flower, four enemy drops and a weekly boss material" do
    Resonator.find_each do |resonator|
      maps = ResonatorMaterialMap.where(resonator: resonator)
      counts = maps.group(:material_type).count

      assert_equal 1, counts["boss_drop"], "#{resonator.name} needs one boss_drop"
      assert_equal 1, counts["flower"], "#{resonator.name} needs one flower"
      assert_equal 4, counts["enemy_drop"], "#{resonator.name} needs four enemy_drop rarities"
      assert_equal 1, counts["weekly_boss_drop"], "#{resonator.name} needs one weekly_boss_drop"
    end
  end

  test "every weapon maps four enemy drop rarities" do
    Weapon.find_each do |weapon|
      assert_equal [ 2, 3, 4, 5 ],
        WeaponMaterialMap.where(weapon: weapon, material_type: "enemy_drop").order(:rarity).pluck(:rarity),
        "#{weapon.name} needs enemy_drop rarities 2-5"
    end
  end

  test "every weapon type has four forgery rarities for each region" do
    Weapon.distinct.pluck(:weapon_type).each do |weapon_type|
      ForgeryRegion::REGIONS.each do |region|
        rarities = WeaponTypeMaterial.where(weapon_type: weapon_type, region: region).order(:rarity).pluck(:rarity)
        assert_equal [ 2, 3, 4, 5 ], rarities, "#{weapon_type}/#{region} forgery drops incomplete"
      end
    end
  end

  test "every boss and weekly challenge material has a source with drop rates for all phases" do
    Material.where(material_type: %w[boss_drop weekly_boss_drop]).where.not(name: "Mysterious Code").find_each do |material|
      assert material.sources.any?, "#{material.name} has no source"

      material.sources.each do |source|
        assert_equal (1..8).to_a, source.drop_rates.where(material_type: material.material_type).order(:sol3_phase).pluck(:sol3_phase),
          "#{source.name} is missing drop rates"
      end
    end
  end

  # Values from the community spreadsheet, the same for every source of a type.
  test "boss, weekly and forgery runs also give the spreadsheet's Shell Credit and EXP" do
    expected = {
      [ "boss_challenge", 3 ] => { [ "credit", 3 ] => 5280, [ "resonator_exp", 3 ] => 5.27, [ "weapon_exp", 3 ] => 5.30 },
      [ "boss_challenge", 7 ] => { [ "credit", 3 ] => 9600, [ "resonator_exp", 4 ] => 3.57, [ "weapon_exp", 4 ] => 3.61 },
      [ "weekly_challenge", 3 ] => { [ "credit", 3 ] => 24000, [ "weapon_exp", 3 ] => 9.59 },
      [ "weekly_challenge", 7 ] => { [ "credit", 3 ] => 54000, [ "weapon_exp", 4 ] => 8.12 },
      [ "forgery_challenge", 7 ] => { [ "credit", 3 ] => 4000 }
    }

    expected.each do |(type, phase), drops|
      Source.where(source_type: type).find_each do |source|
        rows = source.drop_rates.where(sol3_phase: phase, material_type: %w[credit resonator_exp weapon_exp])
        assert_equal drops, rows.to_h { |rate| [ [ rate.material_type, rate.rarity ], rate.avg_quantity.to_f ] }, "#{source.name}, phase #{phase}"
      end
    end
  end

  test "every Resonator and weapon has a known region" do
    assert_empty Resonator.where.not(region: ForgeryRegion::REGIONS).pluck(:name)
    assert_empty Weapon.where.not(region: ForgeryRegion::REGIONS).pluck(:name)
  end

  test "regional seed lists name existing records and match the stored region" do
    assert_empty ::LAHAI_ROI_RESONATORS - Resonator.pluck(:name)
    assert_empty ::LAHAI_ROI_WEAPONS - Weapon.pluck(:name)
    assert_equal ::LAHAI_ROI_RESONATORS.sort, Resonator.where(region: "lahai_roi").pluck(:name).sort
    assert_equal ::LAHAI_ROI_WEAPONS.sort, Weapon.where(region: "lahai_roi").pluck(:name).sort
    assert_equal ::SIERRA_BUFFALO_RESONATORS.sort, Resonator.where(region: "sierra_buffalo").pluck(:name).sort
    assert_equal ::SIERRA_BUFFALO_WEAPONS.sort, Weapon.where(region: "sierra_buffalo").pluck(:name).sort
  end

  # Known pattern: the cost follows the source type, so a new source needs no lookup.
  test "every source costs the Waveplates of its type" do
    costs = {
      "forgery_challenge" => 40, "simulation_challenge" => 40,
      "boss_challenge" => 60, "weekly_challenge" => 60
    }

    Source.find_each do |source|
      assert_equal costs.fetch(source.source_type), source.waveplate_cost, "#{source.name} has an unexpected cost"
    end
  end

  # The game writes places as area, then big region; the region label is that last part.
  test "every source's region is the last part of its location" do
    mismatched = Source.all.reject { |source| source.location.split(", ").last == source.region }
    assert_empty mismatched.map { |source| "#{source.name}: #{source.location} / #{source.region}" }
  end

  # One run gives one weapon type's set. The game may group five domains under one
  # name; a shared source would count runs for two weapon types only once.
  test "every forgery source drops the set of exactly one weapon type" do
    Source.where(source_type: "forgery_challenge").find_each do |source|
      weapon_types = WeaponTypeMaterial.where(material: source.materials).distinct.pluck(:weapon_type)
      assert_equal 1, weapon_types.size, "#{source.name} drops sets for #{weapon_types.sort.join(', ')}"
    end
  end

  # The planner cannot tell a missing skill set from a Resonator that has none.
  test "Resonators that level skills with their own enemy drops have all four rarities" do
    sets = ResonatorMaterialMap.where(material_type: "skill_enemy_drop").order(:rarity).group_by { |map| map.resonator.name }

    assert_equal({ "Rover-Aero" => [ 2, 3, 4, 5 ] }, sets.transform_values { |maps| maps.map(&:rarity) })
  end

  test "every forgery source drops a whole set, and every forgery material has a source" do
    forgery = Material.where(material_type: "forgery_drop")
    assert_empty forgery.where.missing(:sources).pluck(:name)

    Source.where(source_type: "forgery_challenge").find_each do |source|
      assert_equal [ 2, 3, 4, 5 ], source.materials.order(:rarity).pluck(:rarity), "#{source.name} drops an incomplete set"
      assert_equal (3..7).to_a, source.drop_rates.distinct.order(:sol3_phase).pluck(:sol3_phase),
        "#{source.name} is missing drop rates"
    end
  end
end
